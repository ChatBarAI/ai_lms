# Every lesson across all courses (/admin/lessons). Lessons within one course,
# with reordering, live in Admin::LessonsController (/admin/courses/:slug/lessons).
# Kept separate so the sidebar highlights "Lessons" here and "Courses" there.
class Admin::CatalogLessonsController < Admin::BaseController
  STATUSES = %w[published draft].freeze

  def index
    @courses = Course.order(:title)
    @subjects = Subject.order(:name) if helpers.subjects_enabled?
    @selected_course = @courses.find { |course| course.id.to_s == params[:course_id] } if params[:course_id].present?
    @selected_subject = @subjects&.find { |subject| subject.id.to_s == params[:subject_id] } if params[:subject_id].present?
    @status = params[:status] if STATUSES.include?(params[:status])
    @query = params[:q].to_s.strip

    lessons = Lesson.joins(:course)
      .includes(:course, :questions, :lesson_materials, :intro_video_attachment)
      .order("courses.title", :position, :id)
    lessons = lessons.where(course_id: @selected_course.id) if @selected_course
    lessons = lessons.where(courses: { subject_id: @selected_subject.id }) if @selected_subject
    case @status
    when "published" then lessons = lessons.published
    when "draft" then lessons = lessons.where.not(id: Lesson.published)
    end
    lessons = lessons.where("lessons.title ILIKE ?", "%#{Lesson.sanitize_sql_like(@query)}%") if @query.present?

    @pagy, @lessons = pagy(:offset, lessons)
    @learner_counts = Enrollment.active.where(course_id: @lessons.map(&:course_id).uniq).group(:course_id).count
  end
end
