module Api::V1
  class LessonsController < BaseController
    def index
      mod_id = params[:module_id].to_i
      cache_json("modules/#{mod_id}/lessons/p=#{page_param}/pp=#{per_page_param}") do
        mod = CourseModule.find(mod_id)
        paginate(mod.lessons.order(:order_num, :id)).map { |l| Serializers.lesson(l) }
      end
    end

    def show
      id = params[:id].to_i
      cache_json("lessons/#{id}") { Serializers.lesson(Lesson.find(id)) }
    end

    def create
      mod = CourseModule.find(params[:module_id])
      lesson = mod.lessons.new(lesson_params)
      if (file = params[:file]).present?
        lesson.file_path = Uploads::LocalStorage.save_pdf(file)
        lesson.file_type = "pdf"
      end
      lesson.save!
      Rails.cache.delete_matched("modules/#{mod.id}/lessons/*") rescue nil
      render json: Serializers.lesson(lesson), status: :created
    end

    private

    def lesson_params
      params.permit(:name, :order_num, :content_editor)
    end
  end
end
