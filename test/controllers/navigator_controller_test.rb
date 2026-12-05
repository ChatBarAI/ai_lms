require "test_helper"

class NavigatorControllerTest < ActionDispatch::IntegrationTest
  test "navigator is reachable from the header and open to guests when guest access is on" do
    get navigator_path

    assert_response :success
    assert_select "a[href=?]", navigator_path, text: "Navigator"
    assert_select "#navigator h1", text: "Navigator"
  end

  test "navigator asks guests to sign in when guest access is off" do
    SiteSetting.current.update!(allow_guest_access: false)

    get navigator_path

    assert_redirected_to new_user_session_path
  end

  test "disabled subjects keep navigator in the header and start browsing at courses" do
    SiteSetting.current.update!(subjects_enabled: false)

    get root_path
    assert_response :success
    assert_select "nav a[href=?]", navigator_path
    assert_select "nav a[href=?]", subjects_path, count: 0

    get navigator_path

    assert_response :success
    assert_select "#navigator ol > li", count: 3
    assert_select "#navigator [data-level=subject]", count: 0
    assert_select "#navigator a[href=?]", subject_path(subjects(:math)), count: 0
    assert_select "[data-navigator-target=caption][data-level=course]", text: "1 course"
    assert_select "li[data-level=course][data-name=Algebra] button[aria-pressed=true]"
    assert_select "[data-level=lesson][data-parent=?]:not([hidden])", courses(:algebra).id.to_s
    assert_select "li[data-level=course][data-name='Draft Course']", count: 0
    assert_select "li[data-level=course][data-name='Physics 101']", count: 0
  end

  test "disabled subjects include ungrouped courses and retain the student's current lesson" do
    SiteSetting.current.update!(subjects_enabled: false)
    courses(:algebra).update!(subject: nil)
    progresses(:student_intro).update!(status: :completed)
    sign_in users(:student)

    get navigator_path

    assert_response :success
    assert_select "li[data-level=course][data-name=Algebra] button[aria-pressed=true]"
    assert_select "li[data-level=lesson][data-name='Quadratic equations']" do
      assert_select "button[aria-pressed=true]"
      assert_select "span", text: "You are here"
    end
    assert_select "a[data-navigator-target=crumb][data-level=course][href=?]", course_path(courses(:algebra))
  end

  test "disabled subjects show a course and lesson outline when the catalogue is empty" do
    SiteSetting.current.update!(subjects_enabled: false)
    Course.update_all(published_at: nil)

    get navigator_path

    assert_response :success
    assert_select "#navigator p", text: "Course → Lesson."
  end

  test "navigator uses the configured terminology" do
    setting = SiteSetting.current
    original_terminology = setting.terminology.deep_dup
    setting.update!(terminology: { "en" => { "course_one" => "Module", "course_other" => "Modules" } })

    get navigator_path

    assert_response :success
    assert_select "#navigator ol > li span", text: "Module"
    assert_select "#navigator [role=tooltip] strong", text: "Several per module"
    assert_select "[data-navigator-target=caption][data-level=course]", text: /modules? in Mathematics/
  ensure
    setting.update!(terminology: original_terminology)
    TerminologyApplier.call
  end

  test "navigator is translated for German learners" do
    student = users(:student)
    student.update!(locale: "de")
    sign_in student

    get navigator_path

    assert_response :success
    assert_select "#navigator h1", text: "Navigator"
    assert_select "#navigator h1", text: "Finde deinen Weg", count: 0
    assert_select "#navigator [role=tooltip] strong", text: "Mehrere pro Fach"
  end

  test "navigator lets visitors explore the real catalogue layer by layer" do
    get navigator_path

    assert_response :success
    assert_select "#navigator [data-controller=navigator]" do
      assert_select "li[data-level=subject][data-name=Mathematics] button[aria-pressed=true]"
      assert_select "[data-navigator-target=group][data-level=course][data-parent=?]:not([hidden])", subjects(:math).id.to_s do
        assert_select "li[data-name=Algebra] button[aria-pressed=true]"
        assert_select "li[data-name='Draft Course']", count: 0
      end
      assert_select "[data-level=lesson][data-parent=?]:not([hidden])", courses(:algebra).id.to_s do
        assert_select "li[data-level=lesson]", count: 2
        assert_select "a[href=?]", course_lesson_path(courses(:algebra), lessons(:intro))
      end
      assert_select "[data-level=inside][data-parent=?]:not([hidden])", lessons(:intro).id.to_s
      assert_select "a[data-navigator-target=crumb][data-level=course][href=?]", course_path(courses(:algebra))
      assert_select "[data-navigator-target=caption][data-level=lesson]", text: "2 lessons in Algebra"
    end
  end

  test "navigator starts at the signed in student's own place" do
    progresses(:student_intro).update!(status: :completed)
    sign_in users(:student)

    get navigator_path

    assert_response :success
    assert_select "li[data-level=lesson][data-name='Quadratic equations']" do
      assert_select "button[aria-pressed=true]"
      assert_select "span", text: "You are here"
    end
    assert_select "li[data-level=lesson][data-name='Intro to Algebra'] span", text: "Done"
    assert_select "button[data-navigator-target=home]", text: "Back to where I am"
  end

  test "navigator links back to the home page's Your path panel" do
    sign_in users(:student)

    get navigator_path

    assert_response :success
    assert_select "#navigator a[href=?]", root_path, text: "Pick up where you left off"
  end

  test "guests get no link back to Your path" do
    get navigator_path

    assert_response :success
    assert_select "#navigator a[href=?]", root_path, count: 0
  end

  test "navigator shows the same course progress as the home page" do
    sign_in users(:student)
    expected = LearningPath.for(users(:student)).first.percentage

    get navigator_path

    assert_response :success
    assert_select "li[data-level=course][data-name=Algebra] span", text: "#{expected}%"
  end

  test "navigator locks every lesson of a course whose prerequisites are unmet" do
    enrollments(:student_in_algebra).destroy!
    CoursePrerequisite.create!(course: courses(:algebra), prerequisite_course: courses(:other_owner_course))
    sign_in users(:student)

    get navigator_path

    assert_response :success
    assert_select "[data-level=lesson][data-parent=?] li[data-level=lesson]", courses(:algebra).id.to_s, count: 2 do |cards|
      cards.each { |card| assert_select card, "span", text: "Locked" }
    end
  end

  test "navigator starts on the course and lesson named in the URL" do
    courses(:other_owner_course).update!(public_access_enabled: true)

    get navigator_path(course: courses(:other_owner_course).slug, lesson: lessons(:physics_lesson).id)

    assert_response :success
    assert_select "li[data-level=subject][data-name=Science] button[aria-pressed=true]"
    assert_select "li[data-level=course][data-name='Physics 101'][data-param=?] button[aria-pressed=true]", courses(:other_owner_course).slug
    assert_select "[data-level=lesson][data-parent=?]:not([hidden])", courses(:other_owner_course).id.to_s do
      assert_select "li[data-level=lesson][data-id=?] button[aria-pressed=true]", lessons(:physics_lesson).id.to_s
    end
    assert_select "a[data-navigator-target=crumb][data-level=course][href=?]", course_path(courses(:other_owner_course))
    # "Back to where I am" still points at the viewer's own place, not the URL's.
    home = [ subjects(:math), courses(:algebra), lessons(:intro) ].map { |record| record.id.to_s }
    assert_select "[data-controller=navigator][data-navigator-home-value=?]", home.to_json
  end

  test "navigator picks a lesson from the URL within the course" do
    get navigator_path(course: courses(:algebra).slug, lesson: lessons(:advanced).id)

    assert_response :success
    assert_select "li[data-level=lesson][data-id=?] button[aria-pressed=true]", lessons(:advanced).id.to_s
    assert_select "li[data-level=lesson][data-id=?] button[aria-pressed=false]", lessons(:intro).id.to_s
    assert_select "[data-level=inside][data-parent=?]:not([hidden])", lessons(:advanced).id.to_s
  end

  test "navigator ignores a URL course or lesson the viewer cannot see" do
    get navigator_path(course: courses(:draft_course).slug)

    assert_response :success
    assert_select "li[data-level=course][data-name=Algebra] button[aria-pressed=true]"

    get navigator_path(course: courses(:algebra).slug, lesson: lessons(:draft_lesson).id)

    assert_response :success
    assert_select "li[data-level=lesson][data-id=?] button[aria-pressed=true]", lessons(:intro).id.to_s

    get navigator_path(course: courses(:algebra).slug, lesson: lessons(:physics_lesson).id)

    assert_response :success
    assert_select "li[data-level=lesson][data-id=?] button[aria-pressed=true]", lessons(:intro).id.to_s
  end
end
