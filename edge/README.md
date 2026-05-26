# edge/ — Axum (Rust) na borda

Proxy reverso minimalista pra Puma via Unix socket, com gzip e jemalloc.

## Build / Run

```bash
# 1. Instalar Rust (uma vez)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh

# 2. Subir Puma no socket Unix
PUMA_SOCKET=/tmp/puma.sock DATABASE_USER=postgres bundle exec puma -C config/puma.rb

# 3. Em outro terminal, subir Axum
cd edge
cargo run --release            # ouve em 0.0.0.0:8080, proxy para /tmp/puma.sock
```

## Env vars

| var | default | descrição |
|---|---|---|
| `PUMA_SOCKET` | `/tmp/puma.sock` | onde o Puma está escutando |
| `EDGE_BIND`   | `0.0.0.0:8080`   | endereço HTTP da borda |
| `STATIC_DIR`  | `./public`       | servido em `/static` direto pelo Axum |

## Teste de carga

```bash
wrk -t8 -c200 -d30s http://localhost:8080/courses
# comparar com:
wrk -t8 -c200 -d30s http://localhost:3000/courses
```
