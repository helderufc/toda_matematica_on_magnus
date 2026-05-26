# Arquitetura

## Entidades e Relacionamentos

```
Course   (1) ──> (N) Module      [course_id FK, ON DELETE CASCADE]
Module   (1) ──> (N) Lesson      [module_id FK, ON DELETE CASCADE]
Module   (1) ──> (0..1) Quiz     [module_id FK UNIQUE, ON DELETE CASCADE]
Quiz     (1) ──> (N) Question    [quiz_id FK, ON DELETE CASCADE]
Question (1) ──> (N) Alternative [question_id FK, ON DELETE CASCADE]
```

## Tabelas do Banco (PostgreSQL)


```sql
-- initial migration
CREATE TABLE courses (
    id          BIGSERIAL    PRIMARY KEY,
    title       VARCHAR(255) NOT NULL,
    category    VARCHAR(100) NOT NULL,
    description TEXT         NOT NULL,
    image_path  VARCHAR(500),
    created_at  TIMESTAMP    NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMP    NOT NULL DEFAULT NOW()
);

CREATE TABLE modules (
    id         BIGSERIAL   PRIMARY KEY,
    name       VARCHAR(50) NOT NULL,
    order_num  INT         NOT NULL,
    image_path VARCHAR(500),
    course_id  BIGINT      NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    created_at TIMESTAMP   NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP   NOT NULL DEFAULT NOW()
);

CREATE TABLE lessons (
    id                BIGSERIAL    PRIMARY KEY,
    name              VARCHAR(255) NOT NULL,
    order_num         INT          NOT NULL,
    file_path         VARCHAR(500),
    file_type         VARCHAR(10),
    content_editor    TEXT,
    content_generated TEXT,
    module_id         BIGINT       NOT NULL REFERENCES modules(id) ON DELETE CASCADE,
    created_at        TIMESTAMP    NOT NULL DEFAULT NOW(),
    updated_at        TIMESTAMP    NOT NULL DEFAULT NOW()
);

CREATE TABLE quizzes (
    id                  BIGSERIAL PRIMARY KEY,
    module_id           BIGINT    NOT NULL UNIQUE REFERENCES modules(id) ON DELETE CASCADE,
    show_wrong_answers  BOOLEAN   NOT NULL DEFAULT FALSE,
    show_correct_answers BOOLEAN  NOT NULL DEFAULT FALSE,
    show_points         BOOLEAN   NOT NULL DEFAULT FALSE,
    created_at          TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE questions (
    id         BIGSERIAL PRIMARY KEY,
    statement  TEXT      NOT NULL,
    points     INT       NOT NULL DEFAULT 1,
    order_num  INT       NOT NULL,
    quiz_id    BIGINT    NOT NULL REFERENCES quizzes(id) ON DELETE CASCADE,
    created_at TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE alternatives (
    id          BIGSERIAL PRIMARY KEY,
    text        TEXT      NOT NULL,
    correct     BOOLEAN   NOT NULL DEFAULT FALSE,
    question_id BIGINT    NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
    created_at  TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMP NOT NULL DEFAULT NOW()
);
```

## Endpoints REST

Apenas GET e POST — sem PATCH, PUT ou DELETE.

### Cursos
| Método | Endpoint | Descrição |
|---|---|---|
| POST | `/courses` | Criar curso (multipart: dados + imagem opcional) |
| GET | `/courses` | Listar cursos |
| GET | `/courses/{id}` | Detalhar curso |

### Módulos
| Método | Endpoint | Descrição |
|---|---|---|
| POST | `/courses/{id}/modules` | Criar módulo (multipart: dados + imagem opcional) |
| GET | `/courses/{id}/modules` | Listar módulos do curso |
| GET | `/modules/{id}` | Detalhar módulo |

### Aulas
| Método | Endpoint | Descrição |
|---|---|---|
| POST | `/modules/{id}/lessons` | Criar aula (multipart: dados + arquivo PDF opcional) |
| GET | `/modules/{id}/lessons` | Listar aulas do módulo |
| GET | `/lessons/{id}` | Detalhar aula |

### IA — Conteúdo da Aula
| Método | Endpoint | Descrição |
|---|---|---|
| POST | `/lessons/{id}/gerar-conteudo` | IA gera conteúdo (fica em memória, não salva) |
| GET | `/lessons/{id}/conteudo-pendente` | Ver conteúdo gerado aguardando decisão |
| POST | `/lessons/{id}/confirmar-conteudo` | Salva conteúdo em `content_editor` no banco |
| POST | `/lessons/{id}/regerar-conteudo` | Gera de novo (sobrescreve pendente em memória) |

### Quiz — Manual
| Método | Endpoint | Descrição |
|---|---|---|
| POST | `/modules/{id}/quiz` | Criar quiz com perguntas e alternativas no body |
| GET | `/modules/{id}/quiz` | Ver quiz salvo |
| POST | `/quiz/{id}` | Configurar exibição (gabarito, erros, pontuação) |
| POST | `/quiz/{id}/questions` | Adicionar pergunta (mín. 2 alternativas, exatamente 1 correta) |
| GET | `/quiz/{id}/questions` | Listar perguntas |
| POST | `/questions/{id}/alternatives` | Adicionar alternativa |
| GET | `/questions/{id}/alternatives` | Listar alternativas |

### Quiz — IA
| Método | Endpoint | Descrição |
|---|---|---|
| POST | `/modules/{id}/quiz/gerar?quantidade=5` | IA gera quiz com base nas aulas (fica em memória) |
| GET | `/modules/{id}/quiz/pendente` | Ver quiz gerado aguardando decisão |
| POST | `/modules/{id}/quiz/confirmar` | Salva quiz no banco (perguntas + alternativas + corretas) |
| POST | `/modules/{id}/quiz/regerar?quantidade=5` | Gera de novo (sobrescreve pendente em memória) |

# Stack Magnus — AVA (Ruby + Rust)

> Arquitetura híbrida: Rails no plano de aplicação, Rust nos hot paths críticos via Magnus (FFI) e Axum como camada HTTP de borda.

| Item | Magnus Stack (AVA) |
|---|---|
| Runtime Ruby | MRI Ruby 3.4 |
| Servidor de borda | Axum (Rust) — proxy reverso + TLS termination |
| Servidor de aplicação | Puma 6.4 (multi-thread, atrás do Axum) |
| Workers / Threads | 4 workers × 15 threads = 60 |
| Modelo de concorrência | Axum async (Tokio) na borda + threads MRI na app |
| Compilador Rust | rustc stable + cargo (release build) |
| JIT / compilador Ruby | YJIT (Ruby 3.4) |
| Alocador de memória | jemalloc (via jemallocator crate no Rust) |
| Serialização JSON | serde_json (Rust) exposto via Magnus gem customizada |
| Heap / memória | ~80 MB × 4 workers = ~320 MB |
| DB pool (total) | 15/worker × 4 = 60 max |
| Redis pool | redis-client 50/worker |
| PostgreSQL max_conn | 100 (configurado) |
| Validação conexão DB | ActiveRecord nativo |
| Reciclagem conexão | gerenciado pelo Rails |
| Cache | Redis (prod mode) |
| Cache TTL leitura | 30s |
| Warmup | Nenhum — Rust não precisa, YJIT aquece nos primeiros requests |
| Compressão HTTP | Habilitada na camada Axum (tower-http) |
| Hash de senha | argon2 (Rust, via gem `argon2` com extensão nativa) |

---

## Arquitetura em camadas

```
Usuário
   ↓
[ Axum — Rust ]         ← borda: TLS, compressão, rate limit, static assets
   ↓
[ Puma — Ruby/Rails ]   ← app: lógica de negócio, ActiveRecord, cache
   ↓              ↓
[ PostgreSQL ]  [ Redis ]
```

O Axum não é um microserviço separado — atua como **servidor de borda embutido** que repassa requests pra Puma via socket Unix, eliminando overhead de TCP loopback.

---

## Gems Ruby

### Servidor e concorrência
| Gem | Versão | Motivo |
|---|---|---|
| `puma` | `~> 6.4` | Servidor threaded — trabalha atrás do Axum via socket Unix |
| `connection_pool` | `~> 2.4` | Pool thread-safe para Redis e outros clients |

### Extensões Rust via Magnus
| Gem | Versão | Motivo |
|---|---|---|
| `argon2` | `~> 2.1` | Hash de senha em Rust puro — zero overhead de C, thread-safe, resistente a timing attacks |
| `blake3-ruby` | `~> 0.4` | Hash ultra-rápido Rust pra checksums de assets/tokens internos |
| `oj` | `~> 3.16` | Fallback JSON em C — usar enquanto gem Magnus/serde_json customizada não estiver pronta |

### Banco de dados
| Gem | Versão | Motivo |
|---|---|---|
| `pg` | `~> 1.5` | Driver PostgreSQL nativo — MRI, sem JDBC |
| `activerecord` | `~> 8.0` | ORM padrão Rails 8 |

### Cache e Redis
| Gem | Versão | Motivo |
|---|---|---|
| `redis-client` | `~> 0.22` | Cliente Redis moderno, thread-safe |

### Segurança e Auth
| Gem | Versão | Motivo |
|---|---|---|
| `devise` | `~> 4.9` | Auth base — configurar pra usar argon2 como encryptor |
| `jwt` | `~> 2.8` | Puro Ruby, zero FFI |
| `rack-attack` | `~> 6.7` | Rate limiting no Rack — complementa o rate limit do Axum |

### Observabilidade
| Gem | Versão | Motivo |
|---|---|---|
| `rack-timeout` | `~> 0.7` | Deadline de request — libera thread se passar de 50ms |

---

## Crates Rust (Cargo.toml)

```toml
[dependencies]
axum            = "0.7"          # servidor HTTP async
tokio           = { version = "1", features = ["full"] }  # runtime async
tower-http      = { version = "0.5", features = ["compression-gzip", "trace"] }
hyper           = "1.0"          # HTTP core do Axum
magnus          = "0.7"          # bridge Ruby <-> Rust
argon2          = "0.5"          # hashing de senha
serde           = { version = "1", features = ["derive"] }
serde_json      = "1"
tikv-jemallocator = "0.5"       # jemalloc como alocador global
```

---

## Por que essa combinação bate o p99

| Gargalo | Solução |
|---|---|
| TLS + compressão bloqueando threads Ruby | Axum absorve na borda, async, sem bloquear Puma |
| Static assets ocupando workers | Axum serve diretamente, zero Rails |
| Hash de senha lento (bcrypt) | argon2 Rust — paralelo, sem GIL |
| JSON pesado em endpoints de lista | serde_json via Magnus — 3–5× mais rápido que Oj em payloads grandes |
| Rate limiting custando request budget | rack-attack + Axum layer — rejeita antes de chegar no Rails |

---

## Gems a evitar

| Gem | Problema |
|---|---|
| `bcrypt` | Mais lento que argon2 Rust e bloqueia GIL durante hash |
| `falcon` | Desnecessário — Axum já faz o papel de servidor async de borda |
| `jemalloc-rb` | Versão Ruby — usar jemallocator crate direto no processo Rust |