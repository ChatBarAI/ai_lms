# Where a student is in one course: its subject, how far through they are and
# the next lesson they can open. The single source for lesson state and
# progress, used by the home page's "Your path" panel, the Navigator, the
# course page and the lesson sidebar.
#
# `next_lesson` is the first published lesson not yet completed that is not
# locked. By default locks follow the course's lesson order (enrolled students
# are never blocked by prerequisites); the Navigator passes the viewer's own
# locks from LessonGating instead, which also cover prerequisites and editors.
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

  # A suggested next step for someone with no unfinished enrolment: the first
  # visible course in learning order that they have not finished and whose
  # prerequisites they have met, optionally inside the given subject. Nil when
  # there is none (see finished_course_ids to tell "finished everything" apart).
  def self.starter(user, subject: nil)
    scope = Course.catalog_visible_to(user).includes(:subject, :prerequisite_courses)
      .where(id: Lesson.published.select(:course_id))
    scope = scope.where(subject:) if subject
    finished = finished_course_ids(user)
    course = scope.order(Arel.sql("learning_order ASC NULLS LAST"), published_at: :asc).find do |candidate|
      !finished.include?(candidate.id) && candidate.missing_prerequisites_for(user).empty?
    end
    course && new(course, nil)
  end

  # Ids of the courses the user has finished, archived enrolments included.
  def self.finished_course_ids(user)
    return Set.new unless user

    user.enrollments.select(&:fully_completed?).to_set(&:course_id)
  end

  # progress: { lesson_id => :completed | :in_progress }, and locked_lesson_ids,
  # can be passed in when the caller has already loaded them for many courses.
  def initialize(course, enrollment, progress: nil, locked_lesson_ids: nil)
    @course = course
    @enrollment = enrollment
    @progress = progress
    @locked_lesson_ids = locked_lesson_ids
  end

  def subject
    course.subject
  end

  def started?
    enrollment.present?
  end

  # Published lessons in order. Uses already-loaded lessons when there are any.
  def lessons
    @lessons ||= course.lessons.loaded? ? course.lessons.select(&:published?) : course.lessons.published.to_a
  end

  # :completed, :in_progress, :locked or nil (not started and open).
  def state_for(lesson)
    return :locked if locked_lesson_ids.include?(lesson.id) && progress[lesson.id].nil?

    progress[lesson.id]
  end

  # The state a lesson badge shows (see LessonStateHelper): :completed,
  # :locked, :current (the next lesson, once enrolled), :in_progress or :open.
  def display_state(lesson)
    state = state_for(lesson)
    return state if state == :completed || state == :locked
    return :current if started? && lesson == next_lesson

    state || :open
  end

  def next_lesson
    return @next_lesson if defined?(@next_lesson)

    @next_lesson = lessons.find { |lesson| !completed?(lesson) && !locked_lesson_ids.include?(lesson.id) }
  end

  def next_lesson_number
    next_lesson && lessons.index(next_lesson) + 1
  end

  def completed_count
    lessons.count { |lesson| completed?(lesson) }
  end

  def percentage
    enrollment ? enrollment.completion_percentage.round : 0
  end

  def finished?
    enrollment.present? && (enrollment.fully_completed? || next_lesson.nil?)
  end

  # Lessons in order with their state for the step dots on the home page:
  # :completed, :current (the next lesson), :locked or :open.
  def lesson_states
    lessons.map do |lesson|
      state = if completed?(lesson) then :completed
      elsif lesson == next_lesson then :current
      elsif locked_lesson_ids.include?(lesson.id) then :locked
      else :open
      end
      [ lesson, state ]
    end
  end

  private

  def completed?(lesson)
    progress[lesson.id] == :completed
  end

  def progress
    @progress ||= if enrollment
      enrollment.progresses.where(status: [ :in_progress, :completed ]).pluck(:lesson_id, :status).to_h { |id, status| [ id, status.to_sym ] }
    else
      {}
    end
  end

  def locked_lesson_ids
    @locked_lesson_ids ||= course.locked_lessons_for(enrollment).keys.to_set
  end
end
