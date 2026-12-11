require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "recent lessons exclude drafts future lessons and private guest courses" do
    lessons(:advanced).update!(published_at: 1.day.from_now)

    get root_path, params: { recent: "lessons" }

    assert_response :success
    assert_select "#recent-publications" do
      assert_select "a[aria-current=true]", text: "Lessons"
      assert_select "h3", text: "Intro to Algebra"
      assert_select "h3", text: "Quadratic equations", count: 0
      assert_select "h3", text: "Draft Lesson", count: 0
      assert_select "h3", text: "Newton's laws", count: 0
    end
  end

  test "recent subjects reflect visible course publication order" do
    sign_in users(:student)
    courses(:other_owner_course).update!(published_at: 1.hour.ago)

    get root_path, params: { recent: "subjects" }

    assert_response :success
    assert_select "#recent-publications h3" do |headings|
      assert_equal [ "Science", "Mathematics" ], headings.map(&:text)
    end

    sign_out users(:student)
    get root_path, params: { recent: "subjects" }
    assert_select "#recent-publications h3", text: "Mathematics"
    assert_select "#recent-publications h3", text: "Science", count: 0
  end

  test "recent filters respect course languages" do
    courses(:other_owner_course).update!(locale: "de")
    student = users(:student)
    student.update!(course_locales: [ "de" ])
    sign_in student

    get root_path, params: { recent: "lessons" }
    assert_select "#recent-publications h3", text: "Newton's laws"
    assert_select "#recent-publications h3", text: "Intro to Algebra", count: 0

    get root_path, params: { recent: "subjects" }
    assert_select "#recent-publications h3", text: "Science"
    assert_select "#recent-publications h3", text: "Mathematics", count: 0
  end

  test "disabled subjects and unknown recent filters fall back to courses" do
    SiteSetting.current.update!(subjects_enabled: false)

    %w[subjects unknown].each do |filter|
      get root_path, params: { recent: filter }
      assert_response :success
      assert_select "#recent-publications a[aria-current=true]", text: "Courses"
      assert_select "#recent-publications h3", text: "Algebra"
      assert_select "#recent-publications a", text: "Subjects", count: 0
    end
  end

  test "empty lesson filter keeps the pills available" do
    Lesson.update_all(published_at: nil)

    get root_path, params: { recent: "lessons" }

    assert_select "#recent-publications a[aria-current=true]", text: "Lessons"
    assert_select "#recent-publications p", text: "No published lessons yet."
  end

  test "renders root for anonymous user" do
    get root_path
    assert_response :success
    assert_select "html[lang=?]", "en"
    assert_match(/Browse subjects/, response.body)
    assert_match(/All courses/, response.body)
  end

  test "uses configured course terminology in public navigation and home actions" do
    setting = SiteSetting.current
    setting.update!(terminology: {
      "en" => {
        "course_one" => "Module",
        "course_other" => "Modules"
      }
    })

    get root_path

    assert_response :success
    assert_select "nav a", text: "Modules"
    assert_select "a", text: "All modules"
    assert_no_match(/>Courses</, response.body)
    assert_no_match(/>All courses</, response.body)
  ensure
    setting&.update!(terminology: {})
  end

  test "signed in German user sees German locale chrome" do
    student = users(:student)
    student.update!(locale: "de")
    sign_in student

    get profile_path

    assert_response :success
    assert_select "html[lang=?]", "de"
    assert_match(/Mein Profil/, response.body)
    assert_select "dt", text: "Sprache"
    assert_select "dd", text: "Deutsch"
  end

  test "anonymous home page lists public recent courses only" do
    get root_path

    assert_response :success
    assert_match(/Algebra/, response.body)
    assert_no_match(/Physics 101/, response.body)
    assert_no_match(/Draft Course/, response.body)
  end

  test "anonymous home page hides recent section when no public courses are available" do
    Course.update_all(public_access_enabled: false)

    get root_path

    assert_response :success
    assert_no_match(/Recently published/, response.body)
    assert_no_match(/No published courses yet/, response.body)
  end

  test "signed in user sees published recent courses but not drafts" do
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_match(/Algebra/, response.body)
    assert_no_match(/Draft Course/, response.body)
  end

  test "signed in student sees only recent items matching course languages" do
    courses(:algebra).update!(locale: "en")
    courses(:other_owner_course).update!(locale: "de")
    student = users(:student)
    student.update!(course_locales: [ "de" ])
    sign_in student

    get root_path

    assert_response :success
    # Language filters the catalogue; an existing enrolment still shows under "Your path".
    recent = css_select("#recent-publications").text
    assert_no_match(/Algebra/, recent)
    assert_match(/Physics 101/, recent)
  end

  test "signed in student does not see future-scheduled items" do
    sign_in users(:student)

    future_course = Course.create!(
      title: "Future Course",
      slug: "future-course",
      subject: subjects(:math),
      owner: users(:instructor),
      published_at: 2.days.from_now
    )

    Lesson.create!(
      course: future_course,
      title: "Future Lesson",
      position: 1,
      body: "Not yet live",
      published_at: 2.days.from_now
    )

    get root_path

    assert_response :success
    assert_no_match(/Future Course/, response.body)
    assert_no_match(/Future Lesson/, response.body)
  end

  test "your path links an enrolled student to their subject, course and next lesson" do
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path" do
      assert_select "a[href=?]", subject_path(subjects(:math))
      assert_select "a[href=?]", course_path(courses(:algebra)) do
        assert_select "span", text: courses(:algebra).description
      end
      assert_select "a[href=?]", course_lesson_path(courses(:algebra), lessons(:intro)), minimum: 2
      assert_select "a[aria-current=step]", count: 1
      assert_select "ol > li", text: /\b\d+\s*·/, count: 0
      assert_select "ol > li span", text: "Subject"
      assert_select "ol > li span", text: "Course"
      assert_select "ol > li span", text: "Next Lesson"
      assert_select "ol > li span", text: "Inside the lesson"
      assert_select "ol > li p", text: lessons(:intro).body.to_plain_text.squish
      assert_select "p", text: /Your progress saves as you go/, count: 0
    end
  end

  test "your path suggests a first step when the student has no enrolment" do
    enrollments(:student_in_algebra).destroy!
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path", text: /Start here/
  end

  test "your path keeps its navigator link when subjects are disabled" do
    SiteSetting.current.update!(subjects_enabled: false)
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path a[href=?]", navigator_path, count: 1
    assert_select "#your-path a[href=?]", subject_path(subjects(:math)), count: 0
  end

  test "starter path keeps its navigator link when subjects are disabled" do
    SiteSetting.current.update!(subjects_enabled: false)
    enrollments(:student_in_algebra).destroy!
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path", text: /Start here/
    assert_select "#your-path a[href=?]", navigator_path, count: 1
  end

  test "your path does not send a student back to a course they have finished" do
    courses(:algebra).update!(learning_order: 1)
    courses(:other_owner_course).update!(learning_order: 2)
    enrollments(:student_in_algebra).update!(completed_at: Time.current)
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path", text: /Start here/
    assert_select "#your-path a[href=?]", course_path(courses(:other_owner_course))
    assert_select "#your-path a[href=?]", course_path(courses(:algebra)), count: 0
  end

  test "your path says so when the student has finished everything" do
    enrollments(:student_in_algebra).update!(completed_at: Time.current)
    Enrollment.create!(user: users(:student), course: courses(:other_owner_course), enrolled_at: 1.day.ago, completed_at: Time.current)
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path", text: /You've finished everything/
    assert_select "#your-path a[href=?]", courses_path
    assert_no_match(/Learn with an AI tutor/, response.body)
  end

  test "my learning links an unfinished enrolment to its next lesson" do
    sign_in users(:student)

    get me_path

    assert_response :success
    assert_select "a[href=?]", course_lesson_path(courses(:algebra), lessons(:intro)), text: /Continue: Lesson 1 of 2/
  end

  test "my learning groups enrolments as in progress, completed and archived" do
    student = users(:student)
    Enrollment.create!(user: student, course: courses(:other_owner_course), enrolled_at: 1.day.ago, completed_at: Time.current)
    archived_course = Course.create!(title: "Old Geometry", subject: subjects(:math), owner: users(:instructor), published_at: 1.month.ago)
    Enrollment.create!(user: student, course: archived_course, enrolled_at: 2.weeks.ago, archived_at: 1.day.ago)
    sign_in student

    get me_path

    assert_response :success
    assert_select "#my-learning-in-progress-heading", text: /In progress\s*1/
    assert_select "a[href=?]", courses_path, text: /Browse/, count: 0
    assert_select "#my-learning-in-progress h3", text: "Algebra"
    assert_select "#my-learning-in-progress h3", count: 1
    assert_select "#my-learning-completed h3", text: "Physics 101"
    assert_select "#my-learning-completed h3", count: 1
    assert_select "details#my-learning-archived:not([open]) h3", text: "Old Geometry"
    assert_select "section, details" do |groups|
      ids = groups.map { |group| group["id"] }.grep(/\Amy-learning-/)
      assert_equal %w[my-learning-in-progress my-learning-completed my-learning-archived], ids
    end
  end

  test "my learning hides groups with no enrolments" do
    sign_in users(:student)

    get me_path

    assert_select "#my-learning-in-progress"
    assert_select "#my-learning-completed", count: 0
    assert_select "#my-learning-archived", count: 0
  end

  test "signed in student with a path sees the your path panel instead of the welcome hero" do
    sign_in users(:student)

    get root_path

    assert_response :success
    assert_select "#your-path"
    assert_no_match(/Learn with an AI tutor/, response.body)
    assert_no_match(/Browse subjects/, response.body)
  end

  test "signed in student with nothing to start still sees the welcome hero" do
    sign_in users(:student)
    Lesson.update_all(published_at: nil)

    get root_path

    assert_response :success
    assert_select "#your-path", count: 0
    assert_match(/Learn with an AI tutor/, response.body)
  end

  test "signed out visitors see the welcome hero and no path panel" do
    get root_path

    assert_response :success
    assert_select "#your-path", count: 0
    assert_match(/Learn with an AI tutor/, response.body)
  end
end
