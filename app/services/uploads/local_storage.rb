module Uploads
  module LocalStorage
    InvalidType = Class.new(StandardError)

    IMAGE_MAGIC = [
      "\x89PNG\r\n\x1A\n".b,
      "\xFF\xD8\xFF".b,
      "GIF87a".b,
      "GIF89a".b
    ].freeze
    WEBP_RIFF = "RIFF".b
    WEBP_TAG  = "WEBP".b
    PDF_MAGIC = "%PDF-".b

    module_function

    def upload_dir
      Pathname.new(ENV.fetch("UPLOAD_DIR", Rails.root.join("storage/uploads").to_s)).tap(&:mkpath)
    end

    def save_image(uploaded)
      bytes = uploaded.read(16) || ""
      uploaded.rewind
      raise InvalidType, "imagem inválida" unless image?(bytes)
      write(uploaded)
    end

    def save_pdf(uploaded)
      bytes = uploaded.read(5) || ""
      uploaded.rewind
      raise InvalidType, "arquivo deve ser PDF" unless bytes.b.start_with?(PDF_MAGIC)
      write(uploaded, ext: ".pdf")
    end

    def image?(bytes)
      b = bytes.b
      return true if IMAGE_MAGIC.any? { |m| b.start_with?(m) }
      b[0, 4] == WEBP_RIFF && b[8, 4] == WEBP_TAG
    end

    def write(uploaded, ext: nil)
      ext ||= File.extname(uploaded.original_filename.to_s)
      name = "#{SecureRandom.hex(16)}#{ext}"
      path = upload_dir.join(name)
      File.open(path, "wb") { |f| IO.copy_stream(uploaded.tempfile, f) }
      uploaded.rewind
      "uploads/#{name}"
    end
  end
end
