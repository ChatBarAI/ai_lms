require "test_helper"

# Issue #52: edits and deletes in a module warn when learners have progress there.
# Fixtures: algebra has one learner (student) whose intro progress is in_progress.
class LearnerProgressWarningsTest < ActionDispatch::IntegrationTest
  ONE_LEARNER = "1 learner has progress in this course. Changes affect them. Continue?".freeze

  setup do
    @course = courses(:algebra)
    @lesson = lessons(:intro)
    @enrollment = enrollments(:student_in_algebra)
  end

  test "course and lesson Edit buttons confirm first when a learner has progress" do
    sign_in users(:instructor)

    get course_path(@course)
    assert_select "a[href=?][data-turbo-method=get][data-turbo-confirm=?]", edit_course_path(@course), ONE_LEARNER

    get course_lesson_path(@course, @lesson)
    assert_select "a[href=?][data-turbo-method=get][data-turbo-confirm=?]", edit_course_lesson_path(@course, @lesson), ONE_LEARNER
  end

  test "a course without learner progress has plain Edit links" do
    sign_in users(:instructor)
    get course_path(courses(:draft_course))
    assert_select "a[href=?]", edit_course_path(courses(:draft_course))
    assert_select "a[data-turbo-confirm]", 0
  end

  test "enrolled learners who have not started anything are not counted" do
    progresses(:student_intro).update!(status: :not_started)
    Enrollment.create!(user: users(:other_student), course: @course)
    sign_in users(:instructor)

    get course_path(@course)
    assert_select "a[href=?]", edit_course_path(@course)
    assert_select "a[data-turbo-confirm]", 0
  end

  test "archived enrolments are not counted" do
    @enrollment.update!(archived_at: Time.current)
    sign_in users(:instructor)

    get course_path(@course)
    assert_select "a[data-turbo-confirm]", 0
  end

  test "an editor previewing the lesson and quiz without enrolling is not counted" do
    @enrollment.destroy!
    sign_in users(:instructor)

    assert_no_difference -> { Enrollment.count + Progress.count + QuestionAnswer.count } do
      get course_lesson_path(@course, @lesson)
      post start_course_lesson_path(@course, @lesson)
      post submit_quiz_course_lesson_path(@course, @lesson), params: { answers: { questions(:intro_q1).id.to_s => "2" } }
    end

    get course_path(@course)
    assert_select "a[data-turbo-confirm]", 0
  end

  test "each learner counts once and the prompt pluralises" do
    @enrollment.progresses.create!(lesson: lessons(:advanced), status: :completed, score: 90)
    Enrollment.create!(user: users(:other_student), course: @course).progresses.create!(lesson: @lesson, status: :in_progress)
    sign_in users(:instructor)

    get course_path(@course)
    assert_select "a[href=?][data-turbo-confirm=?]", edit_course_path(@course),
                  "2 learners have progress in this course. Changes affect them. Continue?"
  end

  test "lesson Edit links on the course edit pages and lesson list confirm first" do
    sign_in users(:admin)
    get edit_admin_course_path(@course)
    assert_select "a[href=?][data-turbo-confirm=?]", edit_course_lesson_path(@course, @lesson), ONE_LEARNER, count: 1

    get admin_course_lessons_path(@course)
    assert_select "a[href=?][data-turbo-method=get][data-turbo-confirm=?]", edit_course_lesson_path(@course, @lesson), ONE_LEARNER, count: 2

    sign_out users(:admin)
    sign_in users(:instructor)
    get edit_course_path(@course)
    assert_select "a[href=?][data-turbo-confirm=?]", edit_course_lesson_path(@course, @lesson), ONE_LEARNER, count: 1
  end

  test "admin lists confirm only for courses with learner progress" do
    physics = courses(:other_owner_course)
    sign_in users(:admin)

    get admin_courses_path
    assert_select "a[href=?][data-turbo-confirm=?]", edit_admin_course_path(@course), ONE_LEARNER
    assert_select "a[href=?]:not([data-turbo-confirm])", edit_admin_course_path(physics)

    get admin_lessons_path
    assert_select "a[href=?][data-turbo-confirm=?]", edit_course_lesson_path(@course, @lesson), ONE_LEARNER, count: 2
    assert_select "a[href=?]:not([data-turbo-confirm])", edit_course_lesson_path(physics, lessons(:physics_lesson)), count: 2
  end

  test "the edit prompt is translated into German" do
    users(:admin).update!(locale: "de")
    sign_in users(:admin)

    get edit_admin_course_path(@course)
    assert_select "a[href=?][data-turbo-confirm=?]", edit_course_lesson_path(@course, @lesson),
                  "1 lernende Person hat Fortschritt in diesem Kurs. Änderungen betreffen sie. Fortfahren?"
  end
end
