# Toda Matemática on Magnus

API REST para um AVA de matemática (cursos → módulos → aulas → quiz), construída sobre a **stack Magnus** — Ruby + Rails 8 + Puma + Postgres + Redis + YJIT, com **Axum (Rust) na borda fazendo edge cache + singleflight + refresh-ahead**. PoC focada em aguentar carga alta e bater de frente com Spring/FastAPI no benchmark.

- Endpoints: `.claude/commands/arquitetura.md`
- Regras de negócio: `.claude/commands/regras-de-negocio.md`
- Requisitos funcionais: `.claude/commands/requisitos-funcionais.md`

---

## Resultado do load test

**k6 — 2700 VUs simultâneos, 2 minutos, GET-only profile:**

| Métrica | Valor |
|---|---|
| Total de requests | **1.5 milhão+** |
| Throughput sustentado | **12.7k rps** |
| Falhas | **0%** |
| Latência median | **37ms** |
| Latência p95 | **136ms** |
| Latência p99 | **219ms** |
| Latência max | 2s |

Reproduzir: `BASE_URL=http://localhost:8080 k6 run script/gets.js` (com a infra completa subida — veja [Como rodar](#como-rodar)).

---

## Stack

| Camada | Tecnologia | Justificativa |
|---|---|---|
| Borda HTTP | **Axum** (Rust) — proxy Unix socket | Tokio async absorve milhares de conexões TCP sem custo de thread |
| Edge cache | **moka** (Rust) — TTL 5s + singleflight + refresh-ahead | Tira o Puma do caminho na maioria dos GETs; elimina cache stampede |
| App | **Puma 6.4** (8 workers × 10 threads) | Equiparado em slots ao benchmark |
| Ruby | 4.0.4, YJIT habilitado | JIT em produção |
| Alocador | jemalloc via `LD_PRELOAD` | Reduz fragmentação em workloads multi-thread MRI |
| Rails | 8.1 (API mode) | Sem views, middleware leve |
| DB | PostgreSQL 16 | Mesmo do benchmark |
| Pool DB | **PgBouncer** (transaction mode, 60 backend conns) | App fica em 240 conexões "lógicas", apenas 60 reais no Postgres |
| Cache app | Redis 7 via `redis-client` + `connection_pool` | TTL 30s nas listagens |
| JSON | `oj` (Mode: rails) | 3-5× mais rápido que stdlib em payloads médios |
| Rate limit | `rack-attack` com store Redis | Contadores compartilhados entre workers |
| Deadline | `rack-timeout` | Libera thread se request passa de 50ms |

---

## Como rodar

A stack inteira roda em Docker (infra + Puma/Rails + Axum). O caminho host-nativo
(gems no rbenv, cargo local) continua disponível como alternativa de dev rápido.

### Opção A — tudo em Docker (recomendado)

**Pré-requisitos:** Docker + Docker Compose. k6 só se for rodar o load test.

```bash
# 1. Libera as portas que o compose usa (se você tem Postgres/Redis no host)
sudo systemctl stop postgresql redis

# 2. Sobe tudo: Postgres + Redis + PgBouncer + Puma + Axum
docker compose up -d --build

# 3. Sanity check (única porta publicada no host é a 8080, do Axum)
curl -s http://localhost:8080/up   # → 200
```

Primeiro boot leva ~1-2 min: o entrypoint do Puma roda `db:prepare` (migrations) e o
`edge` só sobe quando o Puma fica `healthy` (healthcheck = socket Unix criado). Os dados
ficam no volume `postgres_data`; `docker compose down -v` zera tudo (incl. o socket).

| Serviço | Imagem | Porta no host |
|---|---|---|
| `edge` | `Dockerfile.edge` (Axum/Rust) | **8080** |
| `puma` | `Dockerfile` (Rails/Puma) | — (só socket Unix) |
| `pgbouncer` / `postgres` / `redis` | infra | 6432 / 5432 / 6379 |

`puma` e `edge` falam por **Unix socket** num volume compartilhado (`puma_sock:/sock`);
ambos rodam no uid 1000 pra dividirem o socket. Dentro da rede do compose o app alcança
`pgbouncer:6432` e `redis:6379` pelos nomes de serviço, com `prepared_statements` e
`advisory_locks` **off** (exigência do PgBouncer transaction mode).

> **Reverter** o stop do host: `sudo systemctl start postgresql redis`.
> Em production de verdade, troque `SECRET_KEY_BASE` no `.env` (`openssl rand -hex 32`).

### Opção B — host nativo (dev rápido)

**Pré-requisitos extras:** Ruby 4.0.4 (`rbenv install 4.0.4`), Rust + cargo
(`rustup default stable`).

```bash
# 1. Sobe só a infra em Docker
sudo systemctl stop postgresql redis
docker compose up -d postgres redis pgbouncer

# 2. Gems + edge proxy + migrations
bundle install
cd edge && cargo build --release && cd ..
bin/rails db:migrate
RAILS_ENV=production bin/rails db:migrate

# 3. Terminal 1 — Puma em production atrás do socket Unix
RAILS_ENV=production DISABLE_RACK_ATTACK=1 bin/dev

# 4. Terminal 2 — Axum em :8080 fazendo proxy + cache
PUMA_SOCKET=/tmp/puma.sock EDGE_BIND=0.0.0.0:8080 ./edge/target/release/edge

# Sanity check
curl -s http://localhost:8080/up   # → 200
```

### Rodar k6 com dashboard

```bash
ulimit -n 65535
BASE_URL=http://localhost:8080 \
K6_WEB_DASHBOARD=true \
K6_WEB_DASHBOARD_PORT=5000 \
K6_WEB_DASHBOARD_EXPORT=magnus_report.html \
k6 run script/gets.js
```

Dashboard ao vivo em `http://localhost:5000`. Relatório HTML final em `magnus_report.html`.

### Smoke test (5 segundos)

```bash
k6 run --stage 5s:5 --no-thresholds script/gets.js
```

---

## Arquitetura da borda Axum

O proxy faz mais que repassar request. Camadas implementadas em `edge/src/main.rs`:

```
        k6 (2700 VUs)
             │
             ▼
    ┌────────────────────────────────────────────┐
    │           Axum (Tokio async)               │
    │  ┌───────────────────────────────────────┐ │
    │  │ 1. Edge cache (moka, TTL 5s)         │ │
    │  │    → HIT? responde em ~µs            │ │
    │  │                                       │ │
    │  │ 2. Refresh-ahead                     │ │
    │  │    → entrada com idade > 4s? spawn   │ │
    │  │      refresh em background           │ │
    │  │                                       │ │
    │  │ 3. Singleflight (try_get_with)       │ │
    │  │    → cold miss? só 1 req vai upstream│ │
    │  │      restantes esperam o resultado   │ │
    │  └───────────────────────────────────────┘ │
    │  Pool HTTP compartilhado pro Puma          │
    └────────────────────┬───────────────────────┘
                         │ unix:///tmp/puma.sock
                         ▼
    ┌────────────────────────────────────────────┐
    │  Puma 6.4 (8 workers × 10 threads)         │
    │  Rails 8 (production) + YJIT + jemalloc    │
    │  Rails.cache (Redis) — TTL 30s             │
    └──────┬──────────────────────┬──────────────┘
           │                      │
           ▼                      ▼
    ┌─────────────┐        ┌───────────────┐
    │  PgBouncer  │        │     Redis     │
    │  (txn pool) │        │ (cache + IA)  │
    └──────┬──────┘        └───────────────┘
           │
           ▼
    ┌─────────────┐
    │  Postgres   │
    │ (60/100 conn)│
    └─────────────┘
```

### Endpoints cacheáveis no edge

Tudo que **não** seja:
- POST/PUT/DELETE (apenas GET)
- `/up` (health check)
- `*/pendente` (estado da IA muda no Redis fora do HTTP)
- `*/gerar` (mutação)

---

## Variáveis de ambiente

| Var | Default | Uso |
|---|---|---|
| `DATABASE_USER` | `postgres` | usuário do Postgres |
| `DATABASE_PASSWORD` | `123456` | senha (PoC) |
| `DATABASE_HOST` | `localhost` | |
| `DATABASE_PORT` | `6432` | **PgBouncer** por default; troque pra 5432 pra ir direto no Postgres |
| `DATABASE_NAME` | `toda_matematica_production` | |
| `DATABASE_PREPARED_STATEMENTS` | `false` | obrigatório `false` em PgBouncer transaction mode |
| `DATABASE_ADVISORY_LOCKS` | `false` | idem |
| `REDIS_URL` | `redis://localhost:6379/0` | cache + pendentes IA + rack-attack |
| `REDIS_POOL` | `50` | tamanho do pool Redis por worker |
| `WEB_CONCURRENCY` | `8` | workers Puma (= 8 GVLs paralelos) |
| `RAILS_MAX_THREADS` | `10` | threads por worker (= 80 slots totais) |
| `PUMA_BACKLOG` | `16384` | TCP/Unix backlog do Puma |
| `PUMA_SOCKET` | `/tmp/puma.sock` | bind em Unix socket; vazio = TCP em `$PORT` |
| `PORT` | `3000` | porta TCP fallback |
| `EDGE_BIND` | `0.0.0.0:8080` | porta do Axum |
| `EDGE_CACHE_TTL_SECS` | `5` | TTL do edge cache |
| `EDGE_REFRESH_AHEAD_MS` | `1000` | quanto antes de expirar dispara refresh em background |
| `EDGE_CACHE_MAX_ENTRIES` | `10000` | LRU cap |
| `STATIC_DIR` | `./public` | servido em `/static` pelo Axum |
| `UPLOAD_DIR` | `./storage/uploads` | onde imagens e PDFs são gravados (RN13) |
| `PENDING_TTL_SECONDS` | `1800` | TTL dos conteúdos pendentes da IA em Redis (RN14) |
| `SECRET_KEY_BASE` | (em `.env`) | obrigatório em production |
| `RAILS_LOG_LEVEL` | `warn` | reduz I/O síncrono do logger sob carga |
| `DISABLE_RACK_ATTACK` | — | desliga rate limit (use em load test local) |
| `DISABLE_REDIS_CACHE` | — | em dev, cai pra `:memory_store` |

---

## Testes

```bash
bin/rails test                                  # tudo
bin/rails test test/integration/api_flow_test.rb
bin/rails test test/integration/api_flow_test.rb:42   # uma linha
```

Os testes usam Redis DB `15` e diretório próprio de uploads (`tmp/test_uploads`) — isolados de dev.

---

## Endpoints (resumo)

Apenas GET e POST (RN15). Lista completa em `.claude/commands/arquitetura.md`.

```
GET  /up                                       health check
GET  /courses                  ?page=&per_page=  (cache Rails 30s + edge 5s)
POST /courses                  (multipart: dados + image)
GET  /courses/:id                              (cache)
GET  /courses/:id/modules      ?page=&per_page=  (cache)
POST /courses/:id/modules      (multipart: dados + image)
GET  /modules/:id                              (cache)
GET  /modules/:id/lessons      ?page=&per_page=  (cache)
POST /modules/:id/lessons      (multipart: dados + file PDF)
GET  /lessons/:id                              (cache)
POST /lessons/:id/gerar-conteudo               IA stub → Redis (RN14)
GET  /lessons/:id/conteudo-pendente            lê do Redis (não cacheado no edge)
POST /lessons/:id/confirmar-conteudo
POST /lessons/:id/regerar-conteudo
POST /modules/:id/quiz                         manual com perguntas
GET  /modules/:id/quiz                         (cache)
POST /modules/:id/quiz/gerar?quantidade=5      IA stub
GET  /modules/:id/quiz/pendente
POST /modules/:id/quiz/confirmar
POST /modules/:id/quiz/regerar?quantidade=5
POST /quiz/:id                                 configurar exibição
GET  /quiz/:id/questions       ?page=&per_page=  (cache)
POST /quiz/:id/questions
GET  /questions/:id/alternatives ?page=&per_page=  (cache)
POST /questions/:id/alternatives
```

Listagens retornam headers `X-Total-Count`, `X-Page`, `X-Per-Page`. `per_page` clampado em `[1, 100]`.

---

## Diário de otimização

O caminho percorrido pra chegar nos 12.7k rps / p99 219ms, em ordem de descoberta:

1. **Kernel/backlog**: `sysctl somaxconn=65535`, `tcp_max_syn_backlog=65535`, `ulimit -n` alto, `backlog=16384` no `bind` do Puma. Resolveu `http_req_blocked` que estava em segundos.
2. **rack-attack throttling**: 300 req/min era nada perto de 2700 VUs. Flag `DISABLE_RACK_ATTACK=1` no Puma pra load test.
3. **Bug `wrap_parameters`**: Rails envelopava JSON automaticamente, quebrando controllers que liam top-level. Desligado em `config/initializers/wrap_parameters.rb`.
4. **Rails.cache pool size**: default 5 conexões Redis pra 60+ threads = fila. Subido pra `RAILS_MAX_THREADS + 5`.
5. **Production em vez de dev**: dev mode tem logging síncrono + autoload pesado. `RAILS_ENV=production RAILS_LOG_LEVEL=warn` cortou ~50% da latência.
6. **`Oj.optimize_rails`**: serialização JSON 3-5× mais rápida.
7. **Bug crítico no Axum proxy**: cliente hyper sendo construído **por request** em vez de compartilhado via `State`. Single fix derrubou median de 275ms pra 25ms.
8. **Body streaming**: removido `body.collect()` que bufferizava response inteiro antes de devolver. Trocado por `Body::new(body)` que streama byte-a-byte.
9. **Layers Tower removidas**: `ConcurrencyLimitLayer(2000)` criava fila de 700 reqs sob 2700 VUs. `CompressionLayer` queimava CPU sem benefício no benchmark. `TraceLayer` adicionava I/O síncrono.
10. **PgBouncer**: 60 conexões backend pra 240 "client" — defesa: Ruby usa menos conexões reais que Spring/FastAPI.
11. **Edge cache (moka, TTL 5s)**: tira Puma do caminho na maioria dos GETs. Throughput pulou de 1.5k pra 5k rps; p99 caiu de 3s pra 247ms.
12. **Singleflight (`try_get_with`)**: coalesce 100 requests concorrentes em 1 fetch upstream quando entrada expira. Throughput foi pra 12.7k rps.
13. **Refresh-ahead manual**: `AtomicBool` no `CachedResponse` + `tokio::spawn` quando idade > TTL - 1s. Cliente nunca espera renovação; max caiu de 7s pra 2s.

### Coisas que NÃO ajudaram

- **PgBouncer session mode**: testado contra transaction; performance idêntica. Mantido transaction pelo argumento de menos conexões reais.
- **Subir threads pra 240** ou cair pra 64: median não mudou — gargalo era no Axum, não no Puma.
- **Mais workers / menos threads (16 × 4)**: GVL não era o gargalo. Median estável em ~360ms até o bug do client por-request ser corrigido.

---

## Troubleshooting

**`PG::ConnectionBad`** — Postgres não tá no ar ou as credenciais no `.env` não batem. Cheque `docker compose ps`, `pg_isready -p 6432`.

**`Redis::CannotConnectError`** — `docker compose ps`, `redis-cli -h 127.0.0.1 ping`.

**HTTP 429 em massa no k6** — rack-attack throttling. Use `DISABLE_RACK_ATTACK=1` no Puma.

**HTTP 500 com `UnknownAttributeError`** — envie params **top-level** no JSON (ex.: `{"title": "..."}`, não `{"course": {"title": "..."}}`).

**Puma não morre** — `pgrep -af puma` e `pkill -TERM -f "puma 6"`. Se o socket Unix ficou de pé: `rm /tmp/puma.sock` (ou deixa que `bin/dev` agora apaga sozinho).

**`Address already in use`** — Puma rodando duas vezes. `fuser -k 3000/tcp; pkill -9 puma`.

**`too many open files`** no load test — `ulimit -n 65535` na sessão antes do `k6 run`.

**Conexões Postgres estourando** — confira `psql -p 6432 -U postgres pgbouncer -c "SHOW POOLS"`. `cl_waiting > 0` indica fila no PgBouncer.

**Edge cache servindo dado velho** — TTL default 5s. Pra propagar mudanças mais rápido: `EDGE_CACHE_TTL_SECS=1 ./edge/...`.
