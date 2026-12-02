# Data for the Navigator page: every subject
# with visible courses, their courses in learning order, each course's
# published lessons and what is inside them, plus the viewer's progress.
#
# The starting selection is the viewer's current path (their most recent
# unfinished enrolment and its next lesson), otherwise the first lesson of the
# first course of the first subject.
class Navigator
  attr_reader :user

  def initialize(user)
    @user = user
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

  def lessons_for(course)
    course.lessons.select { |lesson| lesson.published_at&.<=(Time.current) }
  end

  # :completed, :in_progress or nil for the viewer.
  def progress_for(lesson)
    progress_by_lesson[lesson.id]
  end

  def completed_count(course)
    lessons_for(course).count { |lesson| progress_for(lesson) == :completed }
  end

  def enrolled?(course)
    enrolled_course_ids.include?(course.id)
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
    @selected_course ||= begin
      courses = courses_for(selected_subject)
      courses.find { |course| course.id == current_path&.course&.id } || first_with_lessons(courses)
    end
  end

  def selected_course_for(subject)
    subject == selected_subject ? selected_course : first_with_lessons(courses_for(subject))
  end

  def selected_lesson_for(course)
    lessons = lessons_for(course)
    return current_path.next_lesson if current_path&.course&.id == course.id && lessons.include?(current_path.next_lesson)

    lessons.find { |lesson| progress_for(lesson) != :completed } || lessons.first
  end

  # The viewer's "you are here" lesson, if they have started something.
  def here_lesson_id
    current_path&.next_lesson&.id
  end

  private

  def first_with_lessons(courses)
    courses.find { |course| lessons_for(course).any? } || courses.first
  end

  def courses_by_subject
    @courses_by_subject ||= Course.catalog_visible_to(user)
      .where.not(subject_id: nil)
      .includes(lessons: [ :lesson_materials, :questions ])
      .order(Arel.sql("learning_order ASC NULLS LAST"), published_at: :asc)
      .group_by(&:subject_id)
  end

  def progress_by_lesson
    @progress_by_lesson ||= if user
      Progress.joins(:enrollment).where(enrollments: { user_id: user.id, archived_at: nil })
        .where(status: [ Progress.statuses[:in_progress], Progress.statuses[:completed] ])
        .pluck(:lesson_id, :status).to_h { |id, status| [ id, status.to_sym ] }
    else
      {}
    end
  end

  def enrolled_course_ids
    @enrolled_course_ids ||= user ? user.enrollments.where(archived_at: nil).pluck(:course_id).to_set : Set.new
  end
end
