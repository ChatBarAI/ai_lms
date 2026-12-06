class HomeController < ApplicationController
  before_action :authenticate_user!, only: :me

  def index
    if SiteSetting.current.allow_guest_access? || user_signed_in?
      course_scope = Course.catalog_visible_to(current_user)
      @show_recent_section = user_signed_in? || course_scope.exists?
      @learning_paths = LearningPath.for(current_user)
      # Signed-out visitors get the welcome hero instead of a path.
      if user_signed_in? && @learning_paths.empty?
        @starter_path = LearningPath.starter(current_user)
        @finished_everything = @starter_path.nil? && LearningPath.finished_course_ids(current_user).any?
      end
      allowed_types = SiteSetting.current.subjects_enabled? ? %w[subjects courses lessons] : %w[courses lessons]
      @recent_type = allowed_types.include?(params[:recent]) ? params[:recent] : "courses"
      @recent_items = case @recent_type
      when "subjects"
        Subject.joins(:courses).merge(course_scope)
          .select("subjects.*, COUNT(courses.id) AS visible_courses_count")
          .group("subjects.id")
          .order(Arel.sql("MAX(courses.published_at) DESC"), id: :desc).limit(6)
      when "lessons"
        Lesson.accessible_by(current_ability).published.where(course_id: course_scope.select(:id))
          .includes(:tags, :rich_text_body, :course, cover_image_attachment: :blob)
          .order(published_at: :desc, id: :desc).limit(6)
      else
        course_scope.includes(:tags).order(published_at: :desc, id: :desc).limit(6)
      end
    end
  end

  def me
    @enrollment_groups = group_enrollments(current_user.enrollments.includes(course: :lessons).to_a)
    @enrollments = @enrollment_groups.values.flatten

    @completion_percentages = @enrollments.to_h { |enrollment| [ enrollment.id, enrollment.completion_percentage ] }
    enrollment_ids = @enrollments.map(&:id)
    @quiz_attempts_by_enrollment = if enrollment_ids.any?
      QuizAttempt.includes(:lesson)
                 .where(enrollment_id: enrollment_ids)
                 .order(:enrollment_id, :submitted_at, :attempt_number)
                 .to_a
                 .group_by(&:enrollment_id)
    else
      {}
    end
    @default_pass_mark = SiteSetting.current.pass_mark

    @completed_per_week = current_user.progresses
                                      .where(status: Progress.statuses[:completed])
                                      .group_by_week(:completed_at, last: 12)
                                      .count
  end

  private

  # In progress first (most recent activity first, not-started courses last), then
  # completed (most recently finished first), then archived (most recently archived first).
  # "Completed" uses Enrollment.completed, the same rule the enrolment card's badge uses.
  def group_enrollments(enrollments)
    ids = enrollments.map(&:id)
    completed_ids = Enrollment.completed.where(id: ids).pluck(:id).to_set
    last_activity = Progress.where(enrollment_id: ids).group(:enrollment_id).maximum(:updated_at)

    archived, current = enrollments.partition(&:archived_at?)
    completed, in_progress = current.partition { |enrollment| completed_ids.include?(enrollment.id) }

    {
      in_progress: in_progress.sort_by { |e| [ last_activity[e.id] ? 0 : 1, -(last_activity[e.id] || e.enrolled_at).to_f ] },
      completed: completed.sort_by { |e| -(e.completed_at || last_activity[e.id] || e.enrolled_at).to_f },
      archived: archived.sort_by { |e| -e.archived_at.to_f }
    }
  end
end
