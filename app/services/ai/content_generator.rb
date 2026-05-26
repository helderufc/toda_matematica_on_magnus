module AI
  class ContentGenerator
    EmptySource = Class.new(StandardError)

    def self.call(lesson)
      source = lesson.content_editor.presence || pdf_text(lesson.file_path)
      raise EmptySource, "aula sem texto legível" if source.blank?

      trimmed = source.to_s.strip[0, 2000]
      <<~MD
        ## Resumo gerado

        #{trimmed}

        ### Tópicos
        - Tópico 1 — visão geral
        - Tópico 2 — pontos chave
        - Tópico 3 — exercícios sugeridos
      MD
    end

    def self.pdf_text(relative_path)
      return nil if relative_path.blank?
      # PoC: não parseia PDF, retorna placeholder previsível para o stub
      "[Conteúdo extraído de #{File.basename(relative_path)} — stub determinístico]"
    end
  end
end
