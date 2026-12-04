# Data for the Navigator page: every subject with visible courses, their
# courses in learning order, and a LearningPath per course for its published
# lessons, lesson state, progress and next lesson.
#
# The starting selection is the viewer's current path (their most recent
# unfinished enrolment and its next lesson), otherwise the first lesson of the
# first course with lessons in the first subject.
class Navigator
  attr_reader :user

  # locks: ->(course) { { lesson_id => blocker } } — the viewer's locks from
  # LessonGating#locked_lessons_for_viewer (prerequisites, lesson order, editors).
  def initialize(user, locks:)
    @user = user
    @locks = locks
  end

  def subjects
    @subjects ||= Subject.where(id: courses_by_subject.keys).order(:name).to_a
  end

  def any?
    subjects.any?
  end

  def courses_for(subject)
    courses_by_subject.fetch(subject.id, [])
  end

  def path_for(course)
    @paths ||= {}
    @paths[course.id] ||= LearningPath.new(course, enrollments_by_course[course.id],
                                           progress: progress_by_lesson,
                                           locked_lesson_ids: @locks.call(course).keys.to_set)
  end

  def current_path
    # The most recent path the navigator can show, i.e. one whose course sits in a subject.
    @current_path = LearningPath.for(user).find { |path| courses_by_subject.fetch(path.course.subject_id, []).include?(path.course) } unless defined?(@current_path)
    @current_path
  end

  def selected_subject
    @selected_subject ||= subjects.find { |subject| subject.id == current_path&.subject&.id } || subjects.first
  end

  def selected_course
    @selected_course ||= selected_course_for(selected_subject)
  end

  def selected_course_for(subject)
    courses = courses_for(subject)
    (courses.find { |course| course.id == current_path&.course&.id } if subject == selected_subject) ||
      courses.find { |course| path_for(course).lessons.any? } || courses.first
  end

  def selected_lesson_for(course)
    path = path_for(course)
    path.next_lesson || path.lessons.first
  end

  # The viewer's "you are here" lesson, if they have started something.
  def here_lesson_id
    current_path&.next_lesson&.id
  end

  private

  def courses_by_subject
    @courses_by_subject ||= Course.catalog_visible_to(user)
      .where.not(subject_id: nil)
      .includes(cover_image_attachment: :blob, lessons: [ :lesson_materials, :questions, { cover_image_attachment: :blob } ])
      .order(Arel.sql("learning_order ASC NULLS LAST"), published_at: :asc)
      .group_by(&:subject_id)
  end

  # One query for the viewer's progress across all their enrolments.
  def progress_by_lesson
    @progress_by_lesson ||= if user
      Progress.joins(:enrollment).where(enrollments: { user_id: user.id, archived_at: nil })
        .where(status: [ :in_progress, :completed ])
        .pluck(:lesson_id, :status).to_h { |id, status| [ id, status.to_sym ] }
    else
      {}
    end
  end

  def enrollments_by_course
    @enrollments_by_course ||= user ? user.enrollments.where(archived_at: nil).index_by(&:course_id) : {}
  end
end
