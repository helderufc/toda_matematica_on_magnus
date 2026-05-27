# syntax=docker/dockerfile:1
# check=error=true

# Imagem de produção do app Rails (Puma). Roda atrás do Axum (Dockerfile.edge),
# falando por Unix socket em /sock/puma.sock (volume compartilhado no compose).
#
# Build standalone: docker build -t magnus-puma .
# Mas o caminho normal é `docker compose up --build` (orquestra socket + infra).

ARG RUBY_VERSION=4.0.4
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

WORKDIR /rails

# Pacotes de runtime: libpq5 (driver pg), jemalloc (alocador multi-thread MRI),
# libvips (image_processing/uploads). curl pro healthcheck-friendly.
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 libvips libpq5 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Production + jemalloc via LD_PRELOAD (YJIT é ligado em config/initializers/yjit.rb).
ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development:test" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# ── Build stage: compila as gems nativas (pg precisa de libpq-dev) ──────────────
FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libvips libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .

RUN bundle exec bootsnap precompile -j 1 app/ lib/

# ── Imagem final ────────────────────────────────────────────────────────────────
FROM base

# Usuário não-root. O dir /sock é criado e dado ao uid 1000 ANTES do volume montar:
# um volume nomeado vazio herda dono/perm do mountpoint da imagem, então o socket
# criado pelo Puma fica acessível ao edge (que roda no mesmo uid).
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash && \
    mkdir -p /sock /rails/storage && \
    chown -R rails:rails /sock /rails/storage

COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /rails /rails

USER 1000:1000

ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Puma lê config/puma.rb: PUMA_SOCKET preenchido → bind no Unix socket.
EXPOSE 3000
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
