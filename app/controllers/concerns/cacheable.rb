module Cacheable
  extend ActiveSupport::Concern

  READ_TTL = 30.seconds # arquitetura.md: "Cache TTL leitura 30s"

  # Cacheia o payload JSON renderizado em string.
  # A chave deve incluir tudo que afeta o output: parâmetros de paginação, escopo, etc.
  def cache_json(key, ttl: READ_TTL)
    json = Rails.cache.fetch(key, expires_in: ttl) { Oj.dump(yield, mode: :rails) }
    render json: json
  end
end
