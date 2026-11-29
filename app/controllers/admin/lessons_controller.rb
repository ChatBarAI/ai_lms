class Admin::LessonsController < Admin::BaseController
  include LearningReports
  before_action :set_course

  def index
    @lessons = @course.lessons.includes(:questions, :lesson_materials, :intro_video_attachment).order(:position, :id)
  end

  # Drag-to-reorder from the index. Ids from other courses are ignored.
  def reorder
    ids = Array(params[:ids]).map(&:to_i)
    lessons = @course.lessons.where(id: ids).index_by(&:id)
    Lesson.transaction do
      ids.each_with_index do |id, idx|
        lessons[id]&.update_column(:position, idx + 1)
      end
    end
    head :no_content
  end

  def report
    load_lesson_report
  end

  def question_report
    load_question_report
  end

  private

  def set_course
    @course = Course.find_by(slug: params[:course_id]) || Course.find(params[:course_id])
  end
end
