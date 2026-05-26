# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project goal

PoC chamada **Magnus Stack** — uma API REST de AVA (cursos → módulos → aulas → quiz). O **objetivo real não é o produto**, é defender Ruby num **benchmark comparativo contra Spring (Java/Netty) e FastAPI (Python/asyncio)**. Decisões arquiteturais são dirigidas por isso: parity de recursos com os concorrentes (`max_connections=100`), config equiparada (workers/threads/pool), e demonstração de que stack Ruby bem engenhada compete com runtimes async-native.

Especs formais ficam em `.claude/commands/`:
- `arquitetura.md` — entidades, DDL, endpoints (apenas GET/POST por RN15), gems
- `regras-de-negocio.md` — RN01 a RN15
- `requisitos-funcionais.md` — RF01 a RF29

## Stack atual (não é mais um skeleton)

```
k6 → Axum (Rust, edge cache + singleflight + refresh-ahead) → unix socket
   → Puma 6 (8 workers × 10 threads, YJIT + jemalloc)
   → Rails 8.1 (API mode, production)
        → Redis 7 (cache + pending IA)
        → PgBouncer (transaction pool) → Postgres 16
```

**Última medição** (2700 VUs, 2 min): 1.5M reqs, 12.7k rps, p99 219ms, 0 falhas. Mexer em qualquer camada arrisca regredir esses números — vê `~/.claude/projects/.../memory/project_benchmark_results.md`.

## Comandos comuns

```bash
# Infra (Postgres + Redis + PgBouncer em Docker)
docker compose up -d
docker compose down -v        # zera volumes

# Subir app pra dev/load test (carrega .env, preloda jemalloc)
bin/dev                                              # development
RAILS_ENV=production DISABLE_RACK_ATTACK=1 bin/dev   # production

# Edge proxy (Rust)
cd edge && cargo build --release
PUMA_SOCKET=/tmp/puma.sock ./edge/target/release/edge

# Testes
bin/rails test                                       # tudo
bin/rails test test/integration/api_flow_test.rb     # arquivo
bin/rails test test/integration/api_flow_test.rb:42  # linha

# Load test (precisa Puma + Axum no ar)
ulimit -n 65535
BASE_URL=http://localhost:8080 \
K6_WEB_DASHBOARD=true K6_WEB_DASHBOARD_PORT=5000 \
K6_WEB_DASHBOARD_EXPORT=magnus_report.html \
k6 run script/gets.js

# Lint / segurança / CI
bin/rubocop                  # rubocop-rails-omakase
bin/brakeman                 # static security
bin/bundler-audit            # CVE check
bin/ci                       # pipeline completo (config/ci.rb)
```

## Armadilhas não-óbvias (são todas reais que custaram tempo)

1. **`Module` é reservado em Ruby** — model do `modules` chama-se `CourseModule` com `self.table_name = "modules"`. Não criar `Module` em nenhum lugar.
2. **Inflector tem `AI` como acrônimo** (em `config/initializers/inflections.rb`) — controllers viraram `LessonAIController` / `QuizAIController`. Zeitwerk vai exigir `AI::` maiúsculo em qualquer novo módulo.
3. **`wrap_parameters` está desligado** (em `config/initializers/wrap_parameters.rb`). Controllers leem params **top-level** (`params[:title]`), não `params[:course][:title]`. Não reativar sem refatorar os controllers.
4. **`prepared_statements` e `advisory_locks` são `false`** em production (`.env` + `config/database.yml`). É obrigatório porque o app fica atrás de PgBouncer em transaction mode. Não reativar a menos que decida sair do PgBouncer.
5. **`PUMA_SOCKET=""` (string vazia) é truthy em Ruby** — o `config/puma.rb` trata explicitamente: vazio = TCP, preenchido = unix socket. Não confiar no `if (s = ENV["PUMA_SOCKET"])`.
6. **`bin/dev` carrega `.env` manualmente no shell** porque `dotenv-rails` só roda em dev/test, não em production. Respeita vars já definidas no shell (override via CLI funciona).
7. **`Postgres max_connections=100`** é inviolável (parity com benchmark). Subir isso enfraquece a defesa do Ruby. Se precisar de mais conexões "lógicas", a saída é PgBouncer transaction mode multiplexando.
8. **Pool do `Rails.cache` (Redis) é setado explicitamente em production.rb e development.rb** com `pool: { size: RAILS_MAX_THREADS + 5 }`. O default 5 vira gargalo com 60+ threads.
9. **Edge cache do Axum tem TTL 5s + refresh-ahead 1s** — dado pode ficar até 5s stale. Pra rotas que mudam (após POST), o TTL é mecanismo de invalidação. Se precisar consistência forte, baixa pra 1s ou exclui a rota em `is_cacheable()` em `edge/src/main.rs`.
10. **Cliente hyper compartilhado via `State` no Axum** — não construir `Client::builder()` dentro do handler. Custou ~250ms median quando estava errado.

## Estrutura do app Rails

- `app/controllers/api/v1/` — todos os controllers de domínio (sem versionamento externo na URL, só namespace interno)
  - `base_controller.rb` inclui concerns `Paginated` (página/page_param + headers `X-Total-Count`) e `Cacheable` (helper `cache_json` que cacheia JSON serializado em string, não objetos)
- `app/services/`
  - `ai/content_generator.rb` e `ai/quiz_generator.rb` — stubs determinísticos (RF12, RF22)
  - `pending_store.rb` — wrapper Redis pra RN14 (conteúdo IA pendente em memória/Redis)
  - `uploads/local_storage.rb` — valida magic bytes pra imagens (RN12) e PDFs (RN03)
- `app/serializers/serializers.rb` — POROs com Oj.dump direto. Para `quiz()`, respeita `loaded?` da association pra evitar reload depois de `quiz.save!`.

## Onde NÃO mexer sem razão forte

- `config/initializers/inflections.rb` — quebra autoload do AI
- `config/initializers/wrap_parameters.rb` — quebra controllers
- `config/puma.rb` (lógica do socket) — testada com várias edge cases
- `edge/src/main.rs` (cliente hyper compartilhado + body streaming) — bug aqui custa 250ms median
- `bin/dev` — orquestra `.env` + jemalloc + socket cleanup
- `docker-compose.yml` (rede + healthcheck do pgbouncer) — DNS interno do compose já mordeu

## Memórias de sessões anteriores

Em `~/.claude/projects/-home-helder-Desenvolvimento-toda-matematica-on-magnus/memory/`:
- decisões duráveis do PoC, resultados de benchmark, lições da jornada de tuning, estilo de comunicação do usuário ("arrocha" = green light imediato)
- consultar antes de propor mudanças estruturais

## Deploy

Kamal está configurado (`config/deploy.yml`, `Dockerfile`, `bin/kamal`), mas **não foi exercitado neste PoC**. O `Dockerfile` atual ainda é o template gerado pelo Rails — não inclui Axum, jemalloc, nem multistage com cargo. Se for dockerizar de verdade (já mencionado pelo user), precisa refazer.
