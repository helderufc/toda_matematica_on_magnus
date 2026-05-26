require "test_helper"

class ApiFlowTest < ActionDispatch::IntegrationTest
  def jpg_fixture
    bytes = ("\xFF\xD8\xFF\xE0".b + "\x00" * 16).force_encoding(Encoding::ASCII_8BIT)
    Rack::Test::UploadedFile.new(StringIO.new(bytes), "image/jpeg", original_filename: "x.jpg")
  end

  def fake_jpg
    bytes = "not actually an image".b
    Rack::Test::UploadedFile.new(StringIO.new(bytes), "image/jpeg", original_filename: "x.jpg")
  end

  def pdf_fixture
    bytes = ("%PDF-1.4\n".b + "fake pdf body".b).force_encoding(Encoding::ASCII_8BIT)
    Rack::Test::UploadedFile.new(StringIO.new(bytes), "application/pdf", original_filename: "x.pdf")
  end

  test "POST /courses cria curso com imagem JPG válida (201) e lista" do
    post "/courses", params: { title: "Mat 1", category: "exatas", description: "desc", image: jpg_fixture }
    assert_response :created
    body = Oj.load(response.body)
    assert body["id"].present?
    assert_match %r{uploads/}, body["image_path"]

    get "/courses"
    assert_response :ok
    assert_equal 1, Oj.load(response.body).length
  end

  test "POST /courses com 'imagem' inválida rejeita magic bytes (415)" do
    post "/courses", params: { title: "X", category: "y", description: "z", image: fake_jpg }
    assert_response :unsupported_media_type
  end

  test "fluxo completo: curso → módulo → aula com PDF → gerar/confirmar conteúdo IA" do
    post "/courses", params: { title: "C", category: "x", description: "d" }
    course_id = Oj.load(response.body)["id"]

    post "/courses/#{course_id}/modules", params: { name: "M1", order_num: 1 }
    mod_id = Oj.load(response.body)["id"]

    post "/modules/#{mod_id}/lessons", params: { name: "Aula 1", order_num: 1, content_editor: "Teorema de Pitágoras: a²+b²=c²", file: pdf_fixture }
    assert_response :created
    lesson_id = Oj.load(response.body)["id"]
    assert_equal "pdf", Oj.load(response.body)["file_type"]

    post "/lessons/#{lesson_id}/gerar-conteudo"
    assert_response :ok
    assert_match(/Resumo gerado/, Oj.load(response.body)["content"])

    get "/lessons/#{lesson_id}/conteudo-pendente"
    assert_response :ok

    post "/lessons/#{lesson_id}/confirmar-conteudo"
    assert_response :ok
    assert_match(/Resumo gerado/, Oj.load(response.body)["content_editor"])

    get "/lessons/#{lesson_id}/conteudo-pendente"
    assert_response :not_found
  end

  test "RN02: question com 1 alternativa correta e 0 incorretas → 422" do
    course = Course.create!(title: "C", category: "x", description: "d")
    mod    = course.modules.create!(name: "M", order_num: 1)
    quiz   = nil
    post "/modules/#{mod.id}/quiz", params: {
      questions: [{ statement: "Q?", alternatives: [{ text: "A", correct: true }] }]
    }
    assert_response :unprocessable_entity
  end

  test "RN09: criar 2 quizzes no mesmo módulo → segundo 422" do
    course = Course.create!(title: "C", category: "x", description: "d")
    mod    = course.modules.create!(name: "M", order_num: 1)
    valid_question = { statement: "Q?", alternatives: [{ text: "A", correct: true }, { text: "B", correct: false }] }

    post "/modules/#{mod.id}/quiz", params: { questions: [valid_question] }
    assert_response :created

    post "/modules/#{mod.id}/quiz", params: { questions: [valid_question] }
    assert_response :unprocessable_entity
  end

  test "RN10: quiz/gerar sem conteúdo nas aulas → 422" do
    course = Course.create!(title: "C", category: "x", description: "d")
    mod    = course.modules.create!(name: "M", order_num: 1)
    mod.lessons.create!(name: "L", order_num: 1) # sem content_editor

    post "/modules/#{mod.id}/quiz/gerar"
    assert_response :unprocessable_entity
  end

  test "paginação em GET /courses respeita page/per_page e expõe X-Total-Count" do
    25.times { |i| Course.create!(title: "C#{i}", category: "x", description: "d") }

    get "/courses?per_page=10"
    assert_response :ok
    assert_equal "25", response.headers["X-Total-Count"]
    assert_equal 10, Oj.load(response.body).length

    get "/courses?per_page=10&page=3"
    assert_response :ok
    assert_equal 5, Oj.load(response.body).length

    get "/courses?per_page=999"
    assert_equal "100", response.headers["X-Per-Page"] # clamp em 100
  end

  test "quiz/regerar sobrescreve pendente" do
    course = Course.create!(title: "C", category: "x", description: "d")
    mod    = course.modules.create!(name: "M", order_num: 1)
    mod.lessons.create!(name: "L", order_num: 1, content_editor: "Conteúdo legível")

    post "/modules/#{mod.id}/quiz/gerar?quantidade=3"
    assert_response :ok
    assert_equal 3, Oj.load(response.body)["questions"].length

    post "/modules/#{mod.id}/quiz/regerar?quantidade=7"
    assert_response :ok
    assert_equal 7, Oj.load(response.body)["questions"].length

    get "/modules/#{mod.id}/quiz/pendente"
    assert_equal 7, Oj.load(response.body)["questions"].length

    post "/modules/#{mod.id}/quiz/confirmar"
    assert_response :created
    assert_equal 7, mod.reload.quiz.questions.count
  end
end
