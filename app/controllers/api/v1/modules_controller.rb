module Api::V1
  class ModulesController < BaseController
    def index
      course_id = params[:course_id].to_i
      cache_json("courses/#{course_id}/modules/p=#{page_param}/pp=#{per_page_param}") do
        course = Course.find(course_id)
        paginate(course.modules.order(:order_num, :id)).map { |m| Serializers.course_module(m) }
      end
    end

    def show
      id = params[:id].to_i
      cache_json("modules/#{id}") { Serializers.course_module(CourseModule.find(id)) }
    end

    def create
      course = Course.find(params[:course_id])
      mod = course.modules.new(module_params)
      if (image = params[:image]).present?
        mod.image_path = Uploads::LocalStorage.save_image(image)
      end
      mod.save!
      Rails.cache.delete_matched("courses/#{course.id}/modules/*") rescue nil
      render json: Serializers.course_module(mod), status: :created
    end

    private

    def module_params
      params.permit(:name, :order_num)
    end
  end
end
