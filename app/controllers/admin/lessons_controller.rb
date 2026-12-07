class Admin::LessonsController < Admin::BaseController
  include LearningReports
  before_action :set_course

  def index
    @lessons = @course.lessons.includes(:questions, :lesson_materials, :intro_video_attachment).order(:position, :id)
  end

  # Drag-to-reorder from the index. Ids from other courses are ignored.
  def reorder
    ids = Array(params[:ids]).map(&:to_i).uniq
    @course.with_lock do
      lessons = @course.lessons.reload.index_by(&:id)
      # Keep omitted lessons (e.g. added since the table loaded) after the requested order.
      ordered_ids = (ids & lessons.keys) + (lessons.keys - ids)
      ordered_ids.each_with_index do |id, idx|
        lessons.fetch(id).update_column(:position, idx + 1)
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
