require "test_helper"

class Admin::LessonsControllerTest < ActionDispatch::IntegrationTest
  test "non-admin cannot view lessons index" do
    sign_in users(:instructor)
    get admin_course_lessons_path(courses(:algebra))
    assert_redirected_to root_path
  end

  test "admin can view lessons index" do
    sign_in users(:admin)
    get admin_course_lessons_path(courses(:algebra))
    assert_response :success
    assert_match "Intro to Algebra", response.body
  end

  test "admin index shows video, tutor and publish controls" do
    lessons(:intro).update!(video_url: "https://www.youtube.com/watch?v=abc123")
    sign_in users(:admin)
    get admin_course_lessons_path(courses(:algebra))
    assert_response :success
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s do
      assert_select "td", text: "YouTube"
      assert_select "td", text: "ChatBar AI"
      assert_select "form[action=?]", unpublish_course_lesson_path(courses(:algebra), lessons(:intro))
    end
    assert_select "tr[data-lesson-id=?] form[action=?]", lessons(:draft_lesson).id.to_s,
      publish_course_lesson_path(courses(:algebra), lessons(:draft_lesson))
    assert_select "input[name=return_to][value=admin_lessons]"
    assert_select "form[action=?] input[name=_method][value=delete]", course_lesson_path(courses(:algebra), lessons(:intro)), count: 0
    assert_select "tbody[data-lessons-sortable-url-value=?]", reorder_admin_course_lessons_path(courses(:algebra))
  end

  test "tutor column is blank when the selected tutor is not configured" do
    lessons(:intro).update!(ai_tutor_provider: "chatbar", cbai_token: nil)
    sign_in users(:admin)
    get admin_course_lessons_path(courses(:algebra))
    assert_response :success
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s do
      assert_select "td", text: "ChatBar AI", count: 0
    end
  end

  test "course edit page links to the lessons index" do
    sign_in users(:admin)
    get edit_admin_course_path(courses(:algebra))
    assert_response :success
    assert_select "a[href=?]", admin_course_lessons_path(courses(:algebra))
  end

  test "lessons index has up and down buttons for each lesson" do
    sign_in users(:admin)
    get admin_course_lessons_path(courses(:algebra))
    assert_response :success
    assert_select "tr[data-lesson-id=?]", lessons(:intro).id.to_s do
      assert_select "button[data-action='lessons-sortable#moveUp'][aria-label=?]", "Move Intro to Algebra up"
      assert_select "button[data-action='lessons-sortable#moveDown'][aria-label=?]", "Move Intro to Algebra down"
    end
  end

  test "course edit page lists lessons with up and down buttons" do
    sign_in users(:admin)
    course = courses(:algebra)
    get edit_admin_course_path(course)
    assert_response :success
    assert_select "ol[data-controller=lessons-sortable][data-lessons-sortable-url-value=?]", reorder_admin_course_lessons_path(course) do
      assert_select "li[data-lesson-id]", course.lessons.count
      assert_select "li[data-lesson-id=?]", lessons(:intro).id.to_s do
        assert_select "[data-lesson-number]", text: "1"
        assert_select "button[data-action='lessons-sortable#moveUp']"
        assert_select "button[data-action='lessons-sortable#moveDown']"
      end
    end
  end

  test "admin can reorder lessons" do
    sign_in users(:admin)
    course = courses(:algebra)
    ids = [ lessons(:draft_lesson), lessons(:intro), lessons(:advanced) ].map(&:id)
    post reorder_admin_course_lessons_path(course), params: { ids: ids }, as: :json
    assert_response :no_content
    assert_equal ids, course.lessons.order(:position).pluck(:id)
    assert_equal [ 1, 2, 3 ], course.lessons.pluck(:position)
  end

  test "partial reorder retains omitted lessons and ignores repeated or foreign ids" do
    sign_in users(:admin)
    course = courses(:algebra)
    other = lessons(:physics_lesson)
    post reorder_admin_course_lessons_path(course), params: {
      ids: [ other.id, lessons(:advanced).id, lessons(:advanced).id ]
    }, as: :json

    assert_response :no_content
    assert_equal [ lessons(:advanced).id, lessons(:intro).id, lessons(:draft_lesson).id ], course.lessons.pluck(:id)
    assert_equal [ 1, 2, 3 ], course.lessons.pluck(:position)
    assert_equal 1, other.reload.position
  end

  test "reorder ignores lessons from other courses" do
    sign_in users(:admin)
    other = lessons(:physics_lesson)
    position_before = other.position
    post reorder_admin_course_lessons_path(courses(:algebra)), params: { ids: [ other.id, lessons(:intro).id ] }, as: :json
    assert_response :no_content
    assert_equal position_before, other.reload.position
  end

  test "non-admin cannot reorder lessons" do
    sign_in users(:instructor)
    post reorder_admin_course_lessons_path(courses(:algebra)), params: { ids: [ lessons(:advanced).id, lessons(:intro).id ] }, as: :json
    assert_redirected_to root_path
    assert_equal 1, lessons(:intro).reload.position
  end
end
