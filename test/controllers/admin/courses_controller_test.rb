require "test_helper"
require "csv"

class Admin::CoursesControllerTest < ActionDispatch::IntegrationTest
  test "new and edit owner dropdowns only list instructors and admins" do
    sign_in users(:admin)

    [ new_admin_course_path, edit_admin_course_path(courses(:algebra)) ].each do |path|
      get path

      assert_response :success
      assert_select "select[name='course[owner_id]']" do
        [ users(:admin), users(:instructor), users(:other_instructor) ].each do |user|
          assert_select "option[value=?]", user.id.to_s, text: user.email
        end
        [ users(:student), users(:other_student) ].each do |user|
          assert_select "option[value=?]", user.id.to_s, count: 0
        end
      end
    end
  end

  test "admin cannot create a course owned by a student" do
    sign_in users(:admin)

    assert_no_difference "Course.count" do
      post admin_courses_path, params: { course: { title: "Student Owned", owner_id: users(:student).id } }
    end

    assert_response :unprocessable_entity
    assert_select "li", text: "Owner must be an instructor or admin"
  end

  test "admin can transfer a course to another instructor or admin" do
    sign_in users(:admin)
    course = courses(:algebra)

    [ users(:other_instructor), users(:admin) ].each do |owner|
      patch admin_course_path(course), params: { course: { owner_id: owner.id } }

      assert_redirected_to admin_courses_path
      assert_equal owner.id, course.reload.owner_id
    end
  end

  test "admin cannot transfer a course to a student by submitting an owner id" do
    sign_in users(:admin)
    course = courses(:algebra)
    original_owner_id = course.owner_id

    patch admin_course_path(course), params: { course: { owner_id: users(:student).id } }

    assert_response :unprocessable_entity
    assert_select "li", text: "Owner must be an instructor or admin"
    assert_equal original_owner_id, course.reload.owner_id
  end

  test "non-admin redirected away" do
    sign_in users(:instructor)
    get admin_courses_path
    assert_redirected_to root_path
  end

  test "admin can list courses" do
    sign_in users(:admin)
    get admin_courses_path
    assert_response :success
    assert_select "th", text: "Access"
    assert_select "span", text: "Public"
  end

  test "admin can sort courses by learning order" do
    courses(:algebra).update!(learning_order: 2)
    courses(:other_owner_course).update!(learning_order: 1)
    sign_in users(:admin)

    get admin_courses_path(sort: "learning_order")

    assert_response :success
    assert_operator response.body.index("Physics 101"), :<, response.body.index("Algebra")
    assert_select "select[name=sort] option[selected][value=learning_order]"
    assert_select "th", text: "Learning order"
    assert_select "tr" do |rows|
      algebra_row = rows.find { |row| row.text.include?("Algebra") }
      assert_select algebra_row, "td", text: "2"
    end
  end

  test "admin hides learning order column for publication date sorting" do
    sign_in users(:admin)

    get admin_courses_path(sort: "published_at")

    assert_response :success
    assert_select "th", { text: "Learning order", count: 0 }
  end

  test "admin course index uses configured terminology" do
    setting = SiteSetting.current
    setting.update!(terminology: {
      "en" => {
        "course_one" => "Module",
        "course_other" => "Modules"
      }
    })
    sign_in users(:admin)

    get admin_courses_path

    assert_response :success
    assert_select "nav a", text: "Modules"
    assert_select "h1", text: "Modules"
    assert_select "a", text: "New Module"
  ensure
    setting&.update!(terminology: {})
  end

  test "admin new course form uses configured terminology" do
    setting = SiteSetting.current
    setting.update!(terminology: {
      "en" => {
        "course_one" => "Module",
        "course_other" => "Modules"
      }
    })
    sign_in users(:admin)

    get new_admin_course_path

    assert_response :success
    assert_select "h1", text: "New Module"
    assert_select "a", text: "← All Modules"
    assert_select "input[type=submit][value='Create Module']"
  ensure
    setting&.update!(terminology: {})
  end

  test "admin can filter courses by subject" do
    sign_in users(:admin)
    get admin_courses_path(subject_id: subjects(:math).id)

    assert_response :success
    assert_match "Filtered by subject: Mathematics", response.body
    assert_match "Algebra", response.body
    assert_match "Draft Course", response.body
    assert_no_match "Physics 101", response.body
  end

  test "admin update does not change slug even if slug param sent" do
    sign_in users(:admin)
    original = courses(:algebra).slug
    patch admin_course_path(courses(:algebra)), params: { course: { title: "Renamed", slug: "hacked-slug", locale: "de" } }
    courses(:algebra).reload
    assert_equal original, courses(:algebra).slug
    assert_equal "Renamed", courses(:algebra).title
    assert_equal "de", courses(:algebra).locale
  end

  test "admin can export courses as CSV" do
    sign_in users(:admin)
    SiteSetting.current.update!(brand_name: "Acme Learning")

    course = courses(:algebra)
    enrollment = enrollments(:student_in_algebra)

    progresses(:student_intro).update!(
      status: :completed,
      score: 85,
      completed_at: 1.day.ago,
      updated_at: 1.day.ago
    )

    Progress.find_or_create_by!(enrollment: enrollment, lesson: lessons(:advanced)) do |p|
      p.status = :in_progress
      p.score = 70
      p.updated_at = 2.days.ago
    end

    Rating.find_or_create_by!(user: users(:student), lesson: lessons(:advanced)) do |rating|
      rating.stars = 4
      rating.comment = "Good"
    end

    Certificate.find_or_create_by!(user: users(:student), course: course)

    get admin_courses_path(format: :csv)

    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_includes response.headers["Content-Disposition"], "acme-learning-courses-#{Date.current}.csv"

    csv = CSV.parse(response.body, headers: true)
    headers = csv.headers

    assert_includes headers, "total_lessons"
    assert_includes headers, "locale"
    assert_includes headers, "published_lessons"
    assert_includes headers, "active_learners"
    assert_includes headers, "completed_progresses"
    assert_includes headers, "in_progress_progresses"
    assert_includes headers, "not_started_progresses"
    assert_includes headers, "avg_score"
    assert_includes headers, "avg_rating"
    assert_includes headers, "avg_course_rating"
    assert_includes headers, "course_ratings_count"
    assert_includes headers, "certificates_issued"

    row = csv.find { |r| r["slug"] == "algebra" }
    assert_not_nil row
    assert_equal "Algebra", row["title"]
    assert_equal "en", row["locale"]
    assert_equal "Mathematics", row["subject"]
    assert_equal "instructor@example.com", row["owner_email"]
    assert_equal "published", row["status"]
    assert_equal "3", row["total_lessons"]
    assert_equal "2", row["published_lessons"]
    assert_equal "1", row["enrollments"]
    assert_equal "1", row["active_learners"]
    assert_equal "1", row["completed_progresses"]
    assert_equal "1", row["in_progress_progresses"]
    assert_equal "0", row["not_started_progresses"]
    assert_equal "2", row["total_progress_records"]
    assert_equal "77.5", row["avg_score"]
    assert_equal "4.5", row["avg_rating"]
    assert_equal "2", row["ratings_count"]
    assert_equal "0", row["course_ratings_count"]
    assert_equal "1", row["certificates_issued"]
    assert row["last_enrollment_at"].present?
    assert row["last_completion_at"].present?
  end

  test "admin can export courses CSV filtered by subject" do
    sign_in users(:admin)

    get admin_courses_path(format: :csv, subject_id: subjects(:math).id)

    assert_response :success
    csv = CSV.parse(response.body, headers: true)

    assert csv.any?
    slugs = csv.map { |r| r["slug"] }
    assert_includes slugs, "algebra"
    assert_includes slugs, "draft-course"
    refute_includes slugs, "physics-101"
  end

  test "admin course show redirects to the course report" do
    sign_in users(:admin)

    get admin_course_path(courses(:algebra))

    assert_redirected_to report_admin_course_path(courses(:algebra))
  end

  test "non-admin cannot reach admin course show" do
    sign_in users(:instructor)

    get admin_course_path(courses(:algebra))

    assert_redirected_to root_path
  end

  test "course report links back to the course edit page" do
    sign_in users(:admin)

    get report_admin_course_path(courses(:algebra))

    assert_response :success
    assert_select "a[href=?]", edit_admin_course_path(courses(:algebra))
    assert_select "a[href=?]", admin_course_path(courses(:algebra)), count: 0
  end

  test "edit shows breadcrumb that stays inside admin" do
    sign_in users(:admin)

    get edit_admin_course_path(courses(:algebra))

    assert_response :success
    assert_select "nav#course-breadcrumb" do
      assert_select "a[href=?]", admin_courses_path, text: "Courses"
      assert_select "a[href=?]", edit_admin_subject_path(subjects(:math)), text: "Mathematics"
      assert_select "[aria-current='page']", text: "Algebra"
    end
  end

  test "edit breadcrumb hides the subject when subjects are turned off" do
    SiteSetting.current.update!(subjects_enabled: false)
    sign_in users(:admin)

    get edit_admin_course_path(courses(:algebra))

    assert_response :success
    assert_select "nav#course-breadcrumb a", count: 1
    assert_select "nav#course-breadcrumb li", count: 2
  end

  test "edit page has a Danger zone with a Delete button and the index list has none" do
    course = courses(:algebra)
    sign_in users(:admin)

    get edit_admin_course_path(course)
    assert_response :success
    assert_select "#course-danger-zone h2", text: "Danger zone"
    assert_select "#course-danger-zone button[data-status-modal-dialog-id-value=delete-course-dialog]", text: "Delete course"
    assert_select "#delete-course-dialog[role=dialog]" do
      assert_select "h3", text: "Delete this course?"
      assert_select "[data-delete-dialog-body]", text: /#{Regexp.escape(course_url(course))} will stop working. This cannot be undone/
      assert_select "form[action=?] input[name=_method][value=delete]", admin_course_path(course)
      assert_select "button", text: "Cancel"
    end

    get admin_courses_path
    assert_response :success
    assert_select "a[href=?]", edit_admin_course_path(course)
    assert_select "form[action=?] input[name=_method][value=delete]", admin_course_path(course), count: 0
  end

  test "Danger zone lists every reason a course can't be deleted and offers no Delete" do
    course = courses(:algebra)
    CoursePrerequisite.create!(course: courses(:other_owner_course), prerequisite_course: course)
    Certificate.create!(user: users(:student), course: course)
    sign_in users(:admin)

    get edit_admin_course_path(course)
    assert_response :success
    assert_select "#delete-course-dialog" do
      assert_select "h3", text: "This course can't be deleted yet"
      assert_select "[data-delete-dialog-body]", text: /certificates have been issued for it/
      assert_select "[data-delete-dialog-body]", text: /require it as a prerequisite \(#{courses(:other_owner_course).title}\)/
      assert_select "[data-delete-dialog-body]", text: /unpublish it instead/
      assert_select "form[action=?]", admin_course_path(course), count: 0
      assert_select "button", text: "OK"
    end
  end

  test "a course with issued certificates is not deleted" do
    course = courses(:draft_course)
    Certificate.create!(user: users(:student), course: course)
    sign_in users(:admin)

    assert_no_difference -> { Course.count } do
      delete admin_course_path(course)
    end
    assert_redirected_to edit_admin_course_path(course)
    assert_match(/certificates/i, flash[:alert])
  end

  test "admin deletes a course and returns to the course list" do
    sign_in users(:admin)

    assert_difference -> { Course.count }, -1 do
      delete admin_course_path(courses(:draft_course))
    end
    assert_redirected_to admin_courses_path
  end

  test "blocked course delete returns to the admin edit page with the reason" do
    course = courses(:algebra)
    CoursePrerequisite.create!(course: courses(:other_owner_course), prerequisite_course: course)
    sign_in users(:admin)

    assert_no_difference -> { Course.count } do
      delete admin_course_path(course)
    end
    assert_redirected_to edit_admin_course_path(course)
    assert flash[:alert].present?
  end

  test "admin can set the course lesson layout" do
    sign_in users(:admin)

    patch admin_course_path(courses(:algebra)), params: { course: { lesson_layout: "slides" } }

    assert_equal "slides", courses(:algebra).reload.lesson_layout
  end

  test "modules list has a publish control on every row that matches its status" do
    courses(:draft_course).update!(published_at: 3.days.from_now) # scheduled
    sign_in users(:admin)

    get admin_courses_path

    assert_response :success
    # published, owned by the instructor
    assert_select "form[action=?] button", unpublish_course_path(courses(:algebra)), text: "Unpublish"
    # published, owned by another instructor: admin can still manage it
    assert_select "form[action=?] button", unpublish_course_path(courses(:other_owner_course)), text: "Unpublish"
    # scheduled is not published yet
    assert_select "form[action=?] button", publish_course_path(courses(:draft_course)), text: "Publish now"
    assert_select "form[action=?]", unpublish_course_path(courses(:draft_course)), count: 0
    assert_select "form[action=?] input[name=return_to][value=admin_courses]", publish_course_path(courses(:draft_course))
    assert_select "tbody tr form[action$='publish']", count: Course.count # matches /publish and /unpublish
  end

  test "admin edit page shows the publish control for the current status" do
    sign_in users(:admin)

    get edit_admin_course_path(courses(:draft_course))
    assert_select "form[action=?] input[name=return_to][value=admin]", publish_course_path(courses(:draft_course))

    get edit_admin_course_path(courses(:algebra))
    assert_select "form[action=?] button", unpublish_course_path(courses(:algebra)), text: "Unpublish"
  end
end
