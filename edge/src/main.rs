// Axum edge — reverse proxy via Unix socket pra Puma com edge cache em memória.
// Build: cargo build --release
// Run:   PUMA_SOCKET=/tmp/puma.sock ./target/release/edge

use std::{
    env,
    path::PathBuf,
    sync::{atomic::{AtomicBool, Ordering}, Arc},
    time::{Duration, Instant},
};

use axum::{
    body::Body,
    extract::State,
    http::{HeaderMap, Method, Request, Response, StatusCode, Uri},
    routing::any,
    Router,
};
use bytes::Bytes;
use http_body_util::BodyExt;
use hyper_util::{
    client::legacy::Client,
    rt::TokioExecutor,
};
use moka::future::Cache;
use tower_http::services::ServeDir;

#[global_allocator]
static GLOBAL: tikv_jemallocator::Jemalloc = tikv_jemallocator::Jemalloc;

// Resposta cacheada — armazena bytes + headers pra reconstruir a Response idêntica.
// `inserted_at` permite calcular idade pra refresh-ahead; `refreshing` é guard que
// impede múltiplos refreshes em background da mesma chave.
struct CachedResponse {
    status: StatusCode,
    headers: HeaderMap,
    body: Bytes,
    inserted_at: Instant,
    refreshing: AtomicBool,
}

#[derive(Clone)]
struct AppState {
    client: hyper_util::client::legacy::Client<hyperlocal_lite::UnixConnector, Body>,
    cache: Cache<String, Arc<CachedResponse>>,
    refresh_at: Duration, // dispara refresh-ahead quando idade >= refresh_at
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt::init();

    let puma_socket: PathBuf =
        env::var("PUMA_SOCKET").unwrap_or_else(|_| "/tmp/puma.sock".to_string()).into();
    let bind_addr = env::var("EDGE_BIND").unwrap_or_else(|_| "0.0.0.0:8080".to_string());
    let static_dir = env::var("STATIC_DIR").unwrap_or_else(|_| "./public".to_string());
    let cache_ttl_secs: u64 = env::var("EDGE_CACHE_TTL_SECS")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(5);
    let cache_max_entries: u64 = env::var("EDGE_CACHE_MAX_ENTRIES")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(10_000);
    let refresh_before_expiry_ms: u64 = env::var("EDGE_REFRESH_AHEAD_MS")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(1000);

    let connector = hyperlocal_lite::UnixConnector::new(puma_socket.clone());
    let client = Client::builder(TokioExecutor::new())
        .pool_idle_timeout(Duration::from_secs(90))
        .pool_max_idle_per_host(256)
        .build(connector);

    // Edge cache: TTL curto (5s default), tira o Puma do caminho na maioria dos GETs.
    let cache: Cache<String, Arc<CachedResponse>> = Cache::builder()
        .max_capacity(cache_max_entries)
        .time_to_live(Duration::from_secs(cache_ttl_secs))
        .build();

    let refresh_at = Duration::from_secs(cache_ttl_secs)
        .saturating_sub(Duration::from_millis(refresh_before_expiry_ms));

    let state = AppState { client, cache, refresh_at };

    let app = Router::new()
        .nest_service("/static", ServeDir::new(static_dir))
        .fallback(any(proxy))
        .with_state(state);

    let listener = tokio::net::TcpListener::bind(&bind_addr).await.unwrap();
    tracing::info!(
        "axum edge → {}, puma socket: {:?}, cache TTL: {}s, refresh-ahead: {}ms before expiry, max entries: {}",
        bind_addr, puma_socket, cache_ttl_secs, refresh_before_expiry_ms, cache_max_entries,
    );
    axum::serve(listener, app).await.unwrap();
}

// Define quais rotas GET podem ser servidas do edge cache.
// Excluímos rotas que leem estado efêmero do Redis (pendente da IA) e o health check.
fn is_cacheable(method: &Method, path: &str) -> bool {
    if *method != Method::GET {
        return false;
    }
    if path == "/up" {
        return false;
    }
    // Estado da IA mora no Redis e muda fora do ciclo HTTP — não cachear.
    if path.contains("pendente") || path.contains("gerar") {
        return false;
    }
    true
}

async fn proxy(
    State(state): State<AppState>,
    req: Request<Body>,
) -> Result<Response<Body>, StatusCode> {
    let method = req.method().clone();
    let path = req.uri().path().to_string();
    let query = req.uri().query().map(|q| q.to_string()).unwrap_or_default();
    let cacheable = is_cacheable(&method, &path);

    if cacheable {
        let key = if query.is_empty() {
            path.clone()
        } else {
            format!("{}?{}", path, query)
        };

        // ── HIT path com refresh-ahead ───────────────────────────────────
        // Se a entrada existe, devolve direto e (se idade ≥ refresh_at) dispara fetch
        // em background sem fazer ninguém esperar. AtomicBool no Arc previne refreshes
        // duplicados da mesma chave.
        if let Some(cached) = state.cache.get(&key).await {
            if cached.inserted_at.elapsed() >= state.refresh_at
                && !cached.refreshing.swap(true, Ordering::Relaxed)
            {
                tokio::spawn(refresh_in_background(state.clone(), key.clone()));
            }
            return Ok(build_response_from_cached(&cached));
        }

        // ── MISS path com singleflight ───────────────────────────────────
        // Cold cache: a primeira request dispara o fetch, as outras concorrentes
        // esperam o resultado dela (try_get_with garante singleflight).
        let state_clone = state.clone();
        let key_clone = key.clone();
        let result = state
            .cache
            .try_get_with::<_, StatusCode>(key, async move {
                fetch_and_cache(state_clone, key_clone).await
            })
            .await
            .map_err(|arc_err| *arc_err);

        return result.map(|c| build_response_from_cached(&c));
    }

    // Non-cacheable (POST/PUT/DELETE, /up, /pendente, /gerar): stream direto pra Puma.
    let (mut parts, body) = req.into_parts();
    parts.uri = rewrite_uri_for_unix(&parts.uri);
    let upstream = Request::from_parts(parts, body);

    match state.client.request(upstream).await {
        Ok(resp) => {
            let (parts, body) = resp.into_parts();
            Ok(Response::from_parts(parts, Body::new(body)))
        }
        Err(_) => Err(StatusCode::BAD_GATEWAY),
    }
}

// Fetch upstream + monta CachedResponse. Usada tanto pelo MISS path (via try_get_with)
// quanto pelo refresh em background.
async fn fetch_and_cache(state: AppState, key: String) -> Result<Arc<CachedResponse>, StatusCode> {
    let upstream_req = build_get_request(&key)?;
    let resp = state
        .client
        .request(upstream_req)
        .await
        .map_err(|_| StatusCode::BAD_GATEWAY)?;
    let (parts, body) = resp.into_parts();
    if !parts.status.is_success() {
        return Err(parts.status);
    }
    let bytes = body
        .collect()
        .await
        .map_err(|_| StatusCode::BAD_GATEWAY)?
        .to_bytes();
    Ok(Arc::new(CachedResponse {
        status: parts.status,
        headers: parts.headers,
        body: bytes,
        inserted_at: Instant::now(),
        refreshing: AtomicBool::new(false),
    }))
}

// Refresh em background: corre fora do hot path da request. Insere o novo valor
// no cache no fim (overwrite), o que reseta TTL e idade no moka.
async fn refresh_in_background(state: AppState, key: String) {
    if let Ok(new_entry) = fetch_and_cache(state.clone(), key.clone()).await {
        state.cache.insert(key, new_entry).await;
    }
    // Em caso de erro: deixa a entrada antiga continuar até expirar naturalmente,
    // e tentar o refresh de novo quando a próxima request chegar near-expiry.
    // O AtomicBool da entrada antiga fica em `true` mas isso é benigno — quando
    // o moka expirar a entrada, ela some.
}

// Reconstrói a request GET pra Puma a partir do path+query do cliente. Headers do cliente
// são intencionalmente descartados: pra rotas cacheable, a chave já é path+query, então
// dois clientes diferentes batendo no mesmo endpoint compartilham o resultado.
fn build_get_request(path_query: &str) -> Result<Request<Body>, StatusCode> {
    let uri: Uri = format!("http://localhost{}", path_query)
        .parse()
        .map_err(|_| StatusCode::BAD_REQUEST)?;
    Request::builder()
        .method(Method::GET)
        .uri(uri)
        .body(Body::empty())
        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)
}

fn build_response_from_cached(cached: &CachedResponse) -> Response<Body> {
    let mut resp = Response::new(Body::from(cached.body.clone()));
    *resp.status_mut() = cached.status;
    *resp.headers_mut() = cached.headers.clone();
    resp
}

fn rewrite_uri_for_unix(uri: &Uri) -> Uri {
    let pq = uri.path_and_query().map(|p| p.as_str()).unwrap_or("/");
    format!("http://localhost{}", pq).parse().unwrap()
}

// ── Mini módulo Unix connector ─────────────────────────────────────────────
mod hyperlocal_lite {
    use std::{
        future::Future,
        path::PathBuf,
        pin::Pin,
        task::{Context, Poll},
    };
    use hyper::Uri;
    use hyper_util::client::legacy::connect::Connection;
    use tokio::net::UnixStream;
    use tower::Service;

    #[derive(Clone)]
    pub struct UnixConnector { path: PathBuf }
    impl UnixConnector { pub fn new(p: PathBuf) -> Self { Self { path: p } } }

    impl Service<Uri> for UnixConnector {
        type Response = UnixStreamWrap;
        type Error = std::io::Error;
        type Future = Pin<Box<dyn Future<Output = Result<Self::Response, Self::Error>> + Send>>;
        fn poll_ready(&mut self, _cx: &mut Context<'_>) -> Poll<Result<(), Self::Error>> { Poll::Ready(Ok(())) }
        fn call(&mut self, _uri: Uri) -> Self::Future {
            let p = self.path.clone();
            Box::pin(async move { UnixStream::connect(p).await.map(UnixStreamWrap) })
        }
    }

    pub struct UnixStreamWrap(pub UnixStream);
    impl Connection for UnixStreamWrap {
        fn connected(&self) -> hyper_util::client::legacy::connect::Connected {
            hyper_util::client::legacy::connect::Connected::new()
        }
    }
    impl hyper::rt::Read for UnixStreamWrap {
        fn poll_read(self: Pin<&mut Self>, cx: &mut Context<'_>, mut buf: hyper::rt::ReadBufCursor<'_>) -> Poll<std::io::Result<()>> {
            use tokio::io::AsyncRead;
            let me = self.get_mut();
            let mut tbuf = tokio::io::ReadBuf::uninit(unsafe { buf.as_mut() });
            match Pin::new(&mut me.0).poll_read(cx, &mut tbuf) {
                Poll::Ready(Ok(())) => { let n = tbuf.filled().len(); unsafe { buf.advance(n) }; Poll::Ready(Ok(())) }
                Poll::Ready(Err(e)) => Poll::Ready(Err(e)),
                Poll::Pending => Poll::Pending,
            }
        }
    }
    impl hyper::rt::Write for UnixStreamWrap {
        fn poll_write(self: Pin<&mut Self>, cx: &mut Context<'_>, b: &[u8]) -> Poll<std::io::Result<usize>> {
            use tokio::io::AsyncWrite;
            Pin::new(&mut self.get_mut().0).poll_write(cx, b)
        }
        fn poll_flush(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
            use tokio::io::AsyncWrite;
            Pin::new(&mut self.get_mut().0).poll_flush(cx)
        }
        fn poll_shutdown(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
            use tokio::io::AsyncWrite;
            Pin::new(&mut self.get_mut().0).poll_shutdown(cx)
        }
    }
}
