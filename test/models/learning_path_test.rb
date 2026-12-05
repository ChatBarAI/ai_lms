require "test_helper"

class LearningPathTest < ActiveSupport::TestCase
  test "points an enrolled student at the first lesson they have not completed" do
    path = LearningPath.for(users(:student)).first

    assert_equal courses(:algebra), path.course
    assert_equal lessons(:intro), path.next_lesson
    assert_equal 1, path.next_lesson_number
    assert_equal [ :current, :open ], path.lesson_states.map(&:last)
  end

  test "moves on once a lesson is complete and skips draft lessons" do
    progresses(:student_intro).update!(status: :completed)

    path = LearningPath.for(users(:student)).first

    assert_equal lessons(:advanced), path.next_lesson
    assert_equal 1, path.completed_count
    assert_equal 2, path.lessons.size
  end

  test "never points at a lesson the lesson order still locks" do
    courses(:algebra).update!(sequential_lessons: true)

    path = LearningPath.for(users(:student)).first

    assert_equal lessons(:intro), path.next_lesson
    assert_equal :locked, path.lesson_states.last.last
  end

  test "leaves out finished and archived enrolments" do
    enrollments(:student_in_algebra).update!(archived_at: Time.current)

    assert_empty LearningPath.for(users(:student))
  end

  test "starter suggests a visible published course with no prerequisites" do
    path = LearningPath.starter(users(:student))

    assert_not path.started?
    assert path.course.published_at <= Time.current
    assert_empty path.course.prerequisite_courses
    assert path.next_lesson
  end

  test "starter skips a course the student has finished" do
    courses(:algebra).update!(learning_order: 1)
    courses(:other_owner_course).update!(learning_order: 2)
    enrollments(:student_in_algebra).update!(completed_at: Time.current)

    assert_equal courses(:other_owner_course), LearningPath.starter(users(:student)).course
  end

  test "starter offers a course once its prerequisites are met" do
    courses(:other_owner_course).update!(learning_order: 1)
    courses(:algebra).update!(learning_order: 2)
    CoursePrerequisite.create!(course: courses(:other_owner_course), prerequisite_course: courses(:algebra))

    assert_equal courses(:algebra), LearningPath.starter(users(:student)).course

    enrollments(:student_in_algebra).update!(completed_at: Time.current)

    assert_equal courses(:other_owner_course), LearningPath.starter(users(:student)).course
  end

  test "starter is nil once the student has finished every course" do
    enrollments(:student_in_algebra).update!(completed_at: Time.current)
    Enrollment.create!(user: users(:student), course: courses(:other_owner_course), enrolled_at: 1.day.ago, completed_at: Time.current)

    assert_nil LearningPath.starter(users(:student))
    assert_equal Set[courses(:algebra).id, courses(:other_owner_course).id], LearningPath.finished_course_ids(users(:student))
  end

  test "state_for reports completed, in progress, locked and open lessons" do
    courses(:algebra).update!(sequential_lessons: true)
    path = LearningPath.for(users(:student)).first

    assert_equal :in_progress, path.state_for(lessons(:intro))
    assert_equal :locked, path.state_for(lessons(:advanced))

    progresses(:student_intro).update!(status: :completed)
    path = LearningPath.for(users(:student)).first

    assert_equal :completed, path.state_for(lessons(:intro))
    assert_nil path.state_for(lessons(:advanced))
  end

  test "uses progress and locks passed in instead of loading them" do
    path = LearningPath.new(courses(:algebra), enrollments(:student_in_algebra),
                            progress: { lessons(:intro).id => :completed }, locked_lesson_ids: Set[lessons(:advanced).id])

    assert_equal :completed, path.state_for(lessons(:intro))
    assert_equal :locked, path.state_for(lessons(:advanced))
    assert_nil path.next_lesson
  end

  test "display_state shows the next lesson as up next and keeps other states" do
    courses(:algebra).update!(sequential_lessons: true)
    path = LearningPath.for(users(:student)).first

    assert_equal :current, path.display_state(lessons(:intro))
    assert_equal :locked, path.display_state(lessons(:advanced))

    path = LearningPath.new(courses(:algebra), enrollments(:student_in_algebra),
                            progress: { lessons(:intro).id => :completed, lessons(:advanced).id => :in_progress }, locked_lesson_ids: Set.new)

    assert_equal :completed, path.display_state(lessons(:intro))
    assert_equal :current, path.display_state(lessons(:advanced))

    path = LearningPath.new(courses(:algebra), enrollments(:student_in_algebra),
                            progress: { lessons(:intro).id => :in_progress, lessons(:advanced).id => :in_progress }, locked_lesson_ids: Set.new)

    assert_equal :in_progress, path.display_state(lessons(:advanced))
  end

  test "display_state shows no up next lesson before enrolling" do
    path = LearningPath.new(courses(:algebra), nil, locked_lesson_ids: Set.new)

    assert_equal :open, path.display_state(lessons(:intro))
  end
end
