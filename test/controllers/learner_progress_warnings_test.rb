require "test_helper"

# Issue #52: edits and deletes in a module warn when learners have progress there.
# Fixtures: algebra has one learner (student) whose intro progress is in_progress.
class LearnerProgressWarningsTest < ActionDispatch::IntegrationTest
  ONE_LEARNER = "1 learner has progress in this course. Changes may affect them.".freeze

  setup do
    @course = courses(:algebra)
    @lesson = lessons(:intro)
    @enrollment = enrollments(:student_in_algebra)
  end

  test "course and lesson Edit buttons confirm first when a learner has progress" do
    sign_in users(:instructor)

    get course_path(@course)
    assert_edit_warning edit_course_path(@course)
    assert_select "#learner-progress-dialog a[data-dialog-fill=link]", text: "Continue editing"
    assert_select "#learner-progress-dialog button[data-dialog-target=closeButton]", text: "Cancel"

    get course_lesson_path(@course, @lesson)
    assert_edit_warning edit_course_lesson_path(@course, @lesson)
  end

  test "a course without learner progress has plain Edit links" do
    sign_in users(:instructor)
    get course_path(courses(:draft_course))
    assert_select "a[href=?]", edit_course_path(courses(:draft_course))
    assert_select "#learner-progress-dialog, [aria-controls=learner-progress-dialog]", 0
  end

  test "enrolled learners who have not started anything are not counted" do
    progresses(:student_intro).update!(status: :not_started)
    Enrollment.create!(user: users(:other_student), course: @course)
    sign_in users(:instructor)

    get course_path(@course)
    assert_select "a[href=?]", edit_course_path(@course)
    assert_select "#learner-progress-dialog, [aria-controls=learner-progress-dialog]", 0
  end

  test "archived enrolments are not counted" do
    @enrollment.update!(archived_at: Time.current)
    sign_in users(:instructor)

    get course_path(@course)
    assert_select "#learner-progress-dialog, [aria-controls=learner-progress-dialog]", 0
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
    assert_select "#learner-progress-dialog, [aria-controls=learner-progress-dialog]", 0
  end

  test "each learner counts once and the prompt pluralises" do
    @enrollment.progresses.create!(lesson: lessons(:advanced), status: :completed, score: 90)
    Enrollment.create!(user: users(:other_student), course: @course).progresses.create!(lesson: @lesson, status: :in_progress)
    sign_in users(:instructor)

    get course_path(@course)
    assert_edit_warning edit_course_path(@course), message: "2 learners have progress in this course. Changes may affect them."
  end

  test "lesson Edit links on the course edit pages and lesson list confirm first" do
    sign_in users(:admin)
    get edit_admin_course_path(@course)
    assert_edit_warning edit_course_lesson_path(@course, @lesson)

    get admin_course_lessons_path(@course)
    assert_edit_warning edit_admin_course_path(@course)
    assert_edit_warning edit_course_lesson_path(@course, @lesson), count: 2

    sign_out users(:admin)
    sign_in users(:instructor)
    get edit_course_path(@course)
    assert_edit_warning edit_course_lesson_path(@course, @lesson)
  end

  test "both admin report links into the editor warn, while instructor report links just view the course" do
    sign_in users(:admin)
    get report_admin_course_path(@course)
    assert_edit_warning edit_admin_course_path(@course), count: 2

    sign_out users(:admin)
    sign_in users(:instructor)
    get report_course_path(@course)
    assert_select "#report-breadcrumb a[href=?]", course_path(@course)
    assert_select "#learner-progress-dialog, [aria-controls=learner-progress-dialog]", 0
  end

  test "return links into an unused course skip the dialog" do
    sign_in users(:admin)
    course = courses(:other_owner_course)
    [ admin_course_lessons_path(course), report_admin_course_path(course) ].each do |path|
      get path
      assert_select "a[href=?]", edit_admin_course_path(course)
      assert_select "#learner-progress-dialog, [aria-controls=learner-progress-dialog]", 0
    end
  end

  test "course settings shortcuts in the lesson editor share the warning" do
    @course.update!(lesson_layout: "slides", rating_mode: "course")
    sign_in users(:instructor)
    get edit_course_lesson_path(@course, @lesson)
    assert_edit_warning edit_course_path(@course), count: 2
  end

  test "admin lists confirm only for courses with learner progress" do
    physics = courses(:other_owner_course)
    sign_in users(:admin)

    get admin_courses_path
    assert_edit_warning edit_admin_course_path(@course)
    assert_select "a[href=?]:not([data-status-modal-dialog-id-value])", edit_admin_course_path(physics)

    get admin_lessons_path
    assert_edit_warning edit_course_lesson_path(@course, @lesson), count: 2
    assert_select "a[href=?]:not([data-status-modal-dialog-id-value])", edit_course_lesson_path(physics, lessons(:physics_lesson)), count: 2
  end

  test "the edit prompt is translated into German" do
    users(:admin).update!(locale: "de")
    sign_in users(:admin)

    get edit_admin_course_path(@course)
    assert_edit_warning edit_course_lesson_path(@course, @lesson), message: "1 lernende Person hat Fortschritt in diesem Kurs. Änderungen können sie betreffen."
    assert_select "#learner-progress-dialog a[data-dialog-fill=link]", text: "Weiter bearbeiten"
  end

  test "the lesson delete dialog says how many learners lose progress" do
    sign_in users(:instructor)

    get edit_course_lesson_path(@course, @lesson)
    assert_select "#delete-lesson-dialog [data-delete-dialog-body]", text: /Deleting this lesson erases progress for 1 learner\.\s+This permanently deletes the lesson/

    get edit_course_lesson_path(@course, lessons(:advanced))
    assert_select "#delete-lesson-dialog [data-delete-dialog-body]", text: /This permanently deletes the lesson/
    assert_select "#delete-lesson-dialog [data-delete-dialog-body]", text: /erases progress/, count: 0
  end

  test "the lesson delete count pluralises and skips archived enrolments" do
    Enrollment.create!(user: users(:other_student), course: @course).progresses.create!(lesson: @lesson, status: :completed, score: 90)
    sign_in users(:instructor)

    get edit_course_lesson_path(@course, @lesson)
    assert_select "#delete-lesson-dialog [data-delete-dialog-body]", text: /erases progress for 2 learners\./

    @enrollment.update!(archived_at: Time.current)
    get edit_course_lesson_path(@course, @lesson)
    assert_select "#delete-lesson-dialog [data-delete-dialog-body]", text: /erases progress for 1 learner\./
  end

  test "the material delete dialog says how many learners lose completion records" do
    material = @lesson.lesson_materials.create!(title: "Pre-read", kind: :html, body: "<p>read this</p>")
    sign_in users(:instructor)

    get edit_course_lesson_lesson_material_path(@course, @lesson, material)
    assert_select "#delete-material-dialog [data-delete-dialog-body]", text: /completion records for it/
    assert_select "#delete-material-dialog [data-delete-dialog-body]", text: /Deleting this material/, count: 0

    @enrollment.lesson_material_acknowledgements.create!(lesson_material: material)
    get edit_course_lesson_lesson_material_path(@course, @lesson, material)
    assert_select "#delete-material-dialog [data-delete-dialog-body]", text: /Deleting this material erases completion records for 1 learner\./
  end

  test "the lesson delete count is translated into German" do
    users(:admin).update!(locale: "de")
    sign_in users(:admin)

    get edit_course_lesson_path(@course, @lesson)
    assert_select "#delete-lesson-dialog [data-delete-dialog-body]", text: /Durch das Löschen dieser Lektion wird der Lernfortschritt von 1 lernenden Person gelöscht\./
  end

  test "question Delete says how many learners lose answers" do
    q1 = questions(:intro_q1)
    q2 = questions(:intro_q2)
    QuestionAnswer.create!(enrollment: @enrollment, question: q1, answer_text: "2")
    other = Enrollment.create!(user: users(:other_student), course: @course)
    other.progresses.create!(lesson: @lesson, status: :in_progress)
    QuestionAnswer.create!(enrollment: other, question: q1, answer_text: "3")
    sign_in users(:instructor)

    get course_lesson_questions_path(@course, @lesson)
    assert_question_dialog q1, /Deleting this question erases answers from 2 learners\./
    assert_question_dialog q2, /\AThis permanently deletes the question/
    assert_select "li[data-question-id] [data-turbo-confirm]", 0

    other.update!(archived_at: Time.current)
    get course_lesson_questions_path(@course, @lesson)
    assert_question_dialog q1, /Deleting this question erases answers from 1 learner\./
  end

  test "the question delete count is translated into German" do
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "2")
    users(:admin).update!(locale: "de")
    sign_in users(:admin)

    get course_lesson_questions_path(@course, @lesson)
    assert_question_dialog questions(:intro_q1), /Durch das Löschen dieser Frage werden die Antworten von 1 lernenden Person gelöscht\./
  end

  private

  def assert_edit_warning(path, count: 1, message: ONE_LEARNER)
    assert_select "#learner-progress-dialog[role=dialog][aria-hidden=true] [data-dialog-fill=message]", count: 1
    assert_select "a[href=?][data-turbo-confirm]", path, count: 0
    assert_select "a[href=?][data-controller=status-modal][data-status-modal-dialog-id-value=learner-progress-dialog]" \
                  "[data-status-modal-link-url-param=?][data-status-modal-message-param=?]", path, path, message, count: count
  end

  def assert_question_dialog(question, message)
    id = "delete-question-#{question.id}-dialog"
    assert_select "li[data-question-id=?] button[type=button][data-status-modal-dialog-id-value=?]", question.id.to_s, id
    assert_select "##{id}[role=dialog][aria-hidden=true]", count: 1 do
      assert_select "[data-delete-dialog-body]", text: message
      assert_select "form[action=?] input[name=_method][value=delete]", course_lesson_question_path(@course, @lesson, question)
    end
  end
end
