module Api::V1
  class CoursesController < BaseController
    def index
      cache_json("courses/index/p=#{page_param}/pp=#{per_page_param}") do
        paginate(Course.order(:id)).map { |c| Serializers.course(c) }
      end
    end

    def show
      id = params[:id].to_i
      cache_json("courses/#{id}") { Serializers.course(Course.find(id)) }
    end

    def create
      course = Course.new(course_params)
      if (image = params[:image]).present?
        course.image_path = Uploads::LocalStorage.save_image(image)
      end
      course.save!
      Rails.cache.delete_matched("courses/index/*") rescue nil
      render json: Serializers.course(course), status: :created
    end

    private

    def course_params
      params.permit(:title, :category, :description)
    end
  end
end
