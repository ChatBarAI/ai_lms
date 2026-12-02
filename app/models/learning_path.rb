# Where a student is in one course: its subject, how far through they are and
# the next lesson they can open. Built for the "Your path" panel on the home page.
#
# `next_lesson` respects the same rules as LessonGating: it is the first
# published lesson not yet completed that the course's lesson order does not
# lock. Enrolled students are never blocked by prerequisites.
class LearningPath
  attr_reader :course, :enrollment

  # Active, unfinished enrolments for the user, most recently worked on first.
  def self.for(user, limit: 3)
    return [] unless user

    user.enrollments
      .where(archived_at: nil, completed_at: nil)
      .joins(:course).merge(Course.published)
      .preload(course: :subject)
      .left_joins(:progresses)
      .group("enrollments.id")
      .order(Arel.sql("MAX(progresses.updated_at) DESC NULLS LAST"), enrolled_at: :desc)
      .limit(limit * 2) # some may turn out fully completed
      .map { |enrollment| new(enrollment.course, enrollment) }
      .reject(&:finished?)
      .first(limit)
  end

  # A suggested first step for someone with no enrolment: the first visible
  # course in learning order, optionally inside the given subject.
  def self.starter(user, subject: nil)
    scope = Course.catalog_visible_to(user).includes(:subject)
      .where.not(id: CoursePrerequisite.select(:course_id))
      .where(id: Lesson.published.select(:course_id))
    scope = scope.where(subject:) if subject
    course = scope.order(Arel.sql("learning_order ASC NULLS LAST"), published_at: :asc).first
    course && new(course, nil)
  end

  def initialize(course, enrollment)
    @course = course
    @enrollment = enrollment
  end

  def subject
    course.subject
  end

  def started?
    enrollment.present?
  end

  def lessons
    @lessons ||= course.lessons.published.to_a
  end

  def completed_lesson_ids
    @completed_lesson_ids ||= enrollment ? enrollment.progresses.completed.pluck(:lesson_id).to_set : Set.new
  end

  def locked_lesson_ids
    @locked_lesson_ids ||= course.locked_lessons_for(enrollment).keys.to_set
  end

  def next_lesson
    return @next_lesson if defined?(@next_lesson)

    @next_lesson = lessons.find { |lesson| !completed_lesson_ids.include?(lesson.id) && !locked_lesson_ids.include?(lesson.id) }
  end

  def next_lesson_number
    next_lesson && lessons.index(next_lesson) + 1
  end

  def completed_count
    lessons.count { |lesson| completed_lesson_ids.include?(lesson.id) }
  end

  def percentage
    enrollment ? enrollment.completion_percentage.round : 0
  end

  def finished?
    enrollment.present? && (enrollment.fully_completed? || next_lesson.nil?)
  end

  # Lesson ids in order with their state, for the step dots.
  def lesson_states
    lessons.map do |lesson|
      state = if completed_lesson_ids.include?(lesson.id) then :done
      elsif lesson == next_lesson then :current
      elsif locked_lesson_ids.include?(lesson.id) then :locked
      else :open
      end
      [ lesson, state ]
    end
  end
end
