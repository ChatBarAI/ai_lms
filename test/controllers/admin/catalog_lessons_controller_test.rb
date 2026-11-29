require "test_helper"

class Admin::CatalogLessonsControllerTest < ActionDispatch::IntegrationTest
  test "non-admin cannot view all lessons" do
    sign_in users(:instructor)
    get admin_lessons_path
    assert_redirected_to root_path
  end

  test "admin sees lessons from every course with links to each course's lessons" do
    sign_in users(:admin)
    get admin_lessons_path
    assert_response :success
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s
    assert_select "tr[data-lesson-id=?]", lessons(:physics_lesson).id.to_s
    assert_select "a[href=?]", admin_course_lessons_path(courses(:other_owner_course))
    assert_select "input[name=return_to][value=admin_all_lessons]"
    assert_select "tr[data-lesson-id] form input[name=_method][value=delete]", 0
  end

  test "sidebar highlights Lessons, not Courses" do
    sign_in users(:admin)
    get admin_lessons_path
    assert_select "nav[aria-label=Admin] a[aria-current=page][href=?]", admin_lessons_path
    assert_select "nav[aria-label=Admin] a[aria-current=page][href=?]", admin_courses_path, count: 0
  end

  test "filters by course" do
    sign_in users(:admin)
    get admin_lessons_path, params: { course_id: courses(:other_owner_course).id }
    assert_select "tr[data-lesson-id=?]", lessons(:physics_lesson).id.to_s
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s, count: 0
  end

  test "filters by subject" do
    SiteSetting.current.update!(subjects_enabled: true)
    sign_in users(:admin)
    get admin_lessons_path, params: { subject_id: subjects(:science).id }
    assert_select "tr[data-lesson-id=?]", lessons(:physics_lesson).id.to_s
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s, count: 0
  end

  test "filters by status" do
    sign_in users(:admin)
    get admin_lessons_path, params: { status: "draft" }
    assert_select "tr[data-lesson-id=?]", lessons(:draft_lesson).id.to_s
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s, count: 0

    get admin_lessons_path, params: { status: "published" }
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s
    assert_select "tr[data-lesson-id=?]", lessons(:draft_lesson).id.to_s, count: 0
  end

  test "searches by title, treating wildcards literally" do
    sign_in users(:admin)
    get admin_lessons_path, params: { q: "quadratic" }
    assert_select "tr[data-lesson-id=?]", lessons(:advanced).id.to_s
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s, count: 0

    get admin_lessons_path, params: { q: "%" }
    assert_select "tr[data-lesson-id]", count: 0
    assert_select "p", text: /match these filters/
  end

  test "publishing from the all-lessons page returns there" do
    sign_in users(:admin)
    post publish_course_lesson_path(courses(:algebra), lessons(:draft_lesson)), params: { return_to: "admin_all_lessons" }
    assert_redirected_to admin_lessons_path
  end
end
