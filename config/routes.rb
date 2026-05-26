Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  scope module: :api do
    scope module: :v1 do
      resources :courses, only: %i[index show create] do
        resources :modules, only: %i[index create]
      end

      resources :modules, only: :show do
        resources :lessons, only: %i[index create]

        get  "quiz",            to: "quizzes#show"
        post "quiz",            to: "quizzes#create"
        post "quiz/gerar",      to: "quiz_ai#gerar"
        get  "quiz/pendente",   to: "quiz_ai#pendente"
        post "quiz/confirmar",  to: "quiz_ai#confirmar"
        post "quiz/regerar",    to: "quiz_ai#regerar"
      end

      resources :lessons, only: :show do
        post "gerar-conteudo",     to: "lesson_ai#gerar"
        get  "conteudo-pendente",  to: "lesson_ai#pendente"
        post "confirmar-conteudo", to: "lesson_ai#confirmar"
        post "regerar-conteudo",   to: "lesson_ai#regerar"
      end

      post "quiz/:id", to: "quizzes#configurar"

      scope path: "quiz/:quiz_id" do
        get  "questions",     to: "questions#index"
        post "questions",     to: "questions#create"
      end

      resources :questions, only: [] do
        resources :alternatives, only: %i[index create]
      end
    end
  end
end
