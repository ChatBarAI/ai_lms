require "test_helper"

class CoursesControllerTest < ActionDispatch::IntegrationTest
  test "index lists only public published courses anonymously" do
    get courses_path
    assert_response :success
    assert_match(/Algebra/, response.body)
    assert_no_match(/Physics 101/, response.body)
  end

  test "index filters published courses by signed in user's course languages" do
    courses(:other_owner_course).update!(locale: "de")
    student = users(:student)
    student.update!(course_locales: [ "de" ])
    sign_in student

    get courses_path

    assert_response :success
    assert_no_match(/Algebra/, response.body)
    assert_match(/Physics 101/, response.body)
  end

  test "index can sort courses by learning order" do
    courses(:algebra).update!(learning_order: 2)
    courses(:other_owner_course).update!(learning_order: 1, public_access_enabled: true)

    get courses_path(sort: "learning_order")

    assert_response :success
    assert_operator response.body.index("Physics 101"), :<, response.body.index("Algebra")
  end

  test "index pages the catalogue and keeps the sort across pages" do
    CoursesController::CATALOGUE_PAGE_SIZE.times do |index|
      courses(:algebra).dup.update!(title: "Extra #{index}", slug: "extra-#{index}", published_at: index.days.ago)
    end

    get courses_path

    assert_response :success
    assert_match(/Extra 0/, response.body)
    assert_no_match(/Algebra/, response.body)
    assert_select "a[href*='page=2']"

    get courses_path(page: 2, sort: "published_at")

    assert_response :success
    assert_match(/Algebra/, response.body)
    assert_no_match(/Extra 0/, response.body)
    assert_select "select[name=sort] option[selected][value=published_at]"
  end

  test "index sends a page past the end to the last page" do
    get courses_path(page: 9)

    assert_redirected_to courses_path(page: 1)
  end

  test "index defaults to publication date and ignores unknown sorts" do
    get courses_path(sort: "not-a-column")

    assert_response :success
    assert_select "select[name=sort] option[selected][value=published_at]"
  end

  test "show published course anonymously" do
    get course_path(courses(:algebra))
    assert_response :success
  end

  test "show private published course sends anonymous user to sign in" do
    get course_path(courses(:other_owner_course))
    assert_redirected_to new_user_session_path
    assert_equal I18n.t("devise.failure.unauthenticated"), flash[:alert]
  end

  test "show draft course sends anonymous user to sign in" do
    get course_path(courses(:draft_course))
    assert_redirected_to new_user_session_path
  end

  test "anonymous user returns to the private course after signing in" do
    course = courses(:other_owner_course)
    password = generated_password
    student = users(:student)
    student.update!(password: password)

    get course_path(course)
    assert_redirected_to new_user_session_path

    post user_session_path, params: { user: { email: student.email, password: password } }
    assert_redirected_to course_path(course)
  end

  test "anonymous user is sent to sign in when guest access is off" do
    SiteSetting.current.update!(allow_guest_access: false)

    get course_path(courses(:algebra))

    assert_redirected_to new_user_session_path
  end

  test "signed in user who is denied still goes home with an alert" do
    sign_in users(:student)

    get course_path(courses(:draft_course))

    assert_redirected_to root_path
    assert flash[:alert].present?
  end

  test "denied JSON request from anonymous user stays forbidden" do
    get course_path(courses(:other_owner_course), format: :json)
    assert_response :forbidden
  end

  test "show draft course allowed for owner" do
    sign_in users(:instructor)
    get course_path(courses(:draft_course))
    assert_response :success
  end

  test "show draft course denied for other instructor" do
    sign_in users(:other_instructor)
    get course_path(courses(:draft_course))
    assert_redirected_to root_path
  end

  test "new requires authentication" do
    get new_course_path
    assert_redirected_to new_user_session_path
  end

  test "instructor can create their own course" do
    sign_in users(:instructor)
    assert_difference -> { Course.count }, 1 do
      post courses_path, params: { course: { title: "Brand New", subject_id: subjects(:math).id, description: "x", locale: "de", public_access_enabled: "1" } }
    end
    assert_redirected_to Course.last
    assert_equal users(:instructor), Course.last.owner
    assert_equal "de", Course.last.locale
    assert Course.last.public_access_enabled?
  end

  test "student cannot create a course" do
    sign_in users(:student)
    assert_no_difference -> { Course.count } do
      post courses_path, params: { course: { title: "Nope", subject_id: subjects(:math).id } }
    end
  end

  test "owner can update their own course" do
    sign_in users(:instructor)
    patch course_path(courses(:algebra)), params: { course: { description: "Updated" } }
    assert_redirected_to courses(:algebra)
    assert_equal "Updated", courses(:algebra).reload.description
  end

  test "owner can update a course's learning order" do
    sign_in users(:instructor)
    patch course_path(courses(:algebra)), params: { course: { learning_order: 3 } }

    assert_redirected_to courses(:algebra)
    assert_equal 3, courses(:algebra).reload.learning_order
  end

  test "owner sees lessons and add lesson action on edit page" do
    sign_in users(:instructor)

    get edit_course_path(courses(:algebra))

    assert_response :success
    assert_match "Lessons in this course", response.body
    assert_match "Intro to Algebra", response.body
    assert_match "Quadratic equations", response.body
    assert_match "Add lesson", response.body
  end

  test "non-owner cannot update another instructor's course" do
    sign_in users(:instructor)
    patch course_path(courses(:other_owner_course)), params: { course: { description: "Hacked" } }
    assert_redirected_to root_path
    assert_not_equal "Hacked", courses(:other_owner_course).reload.description
  end

  test "owner setting a circular prerequisite re-renders edit instead of crashing" do
    CoursePrerequisite.create!(course: courses(:other_owner_course), prerequisite_course: courses(:algebra))
    sign_in users(:instructor)

    patch course_path(courses(:algebra)), params: { course: { prerequisite_course_ids: [ courses(:other_owner_course).id ] } }

    assert_response :unprocessable_entity
    assert_match "circular dependency", response.body
  end

  test "admin can publish and unpublish a course" do
    sign_in users(:admin)
    post publish_course_path(courses(:draft_course))
    assert courses(:draft_course).reload.published?
    post unpublish_course_path(courses(:draft_course))
    assert_not courses(:draft_course).reload.published?
  end

  test "owner can publish and unpublish their own course" do
    sign_in users(:instructor)
    post publish_course_path(courses(:draft_course))
    assert courses(:draft_course).reload.published?
    post unpublish_course_path(courses(:draft_course))
    assert_not courses(:draft_course).reload.published?
  end

  test "a publish that fails to save says so and leaves the course a draft" do
    course = courses(:draft_course)
    course.update_column(:title, "")
    sign_in users(:admin)
    post publish_course_path(course, return_to: "admin_courses")
    assert_redirected_to admin_courses_path
    assert_nil flash[:notice]
    assert_match "Title can't be blank", flash[:alert]
    assert_not course.reload.published?
  end

  test "an unpublish that fails to save says so and leaves the course live" do
    course = courses(:algebra)
    course.update_column(:title, "")
    sign_in users(:admin)
    post unpublish_course_path(course)
    assert_nil flash[:notice]
    assert_match "Title can't be blank", flash[:alert]
    assert course.reload.published?
  end

  test "publish buttons on the edit pages are marked to switch off while the form has unsaved edits" do
    sign_in users(:admin)
    [ edit_course_path(courses(:algebra)), edit_admin_course_path(courses(:algebra)) ].each do |path|
      get path
      assert_select "form[action=?] button[data-unsaved-changes-lock]", unpublish_course_path(courses(:algebra))
    end
  end

  test "course page shows Unpublish with a confirm for a published course" do
    sign_in users(:instructor)
    get course_path(courses(:algebra))

    assert_response :success
    assert_select "form[action=?] button[data-turbo-confirm]", unpublish_course_path(courses(:algebra)), text: "Unpublish"
    assert_select "form[action=?]", publish_course_path(courses(:algebra)), count: 0
  end

  test "course page shows Publish now for a draft course" do
    sign_in users(:instructor)
    get course_path(courses(:draft_course))

    assert_select "form[action=?] button", publish_course_path(courses(:draft_course)), text: "Publish now"
    assert_select "form[action=?]", unpublish_course_path(courses(:draft_course)), count: 0
  end

  test "course page shows Publish now for a scheduled course" do
    course = courses(:draft_course)
    course.update!(published_at: 2.days.from_now)
    sign_in users(:instructor)
    get course_path(course)

    assert_select "form[action=?] button", publish_course_path(course), text: "Publish now"
    assert_select "form[action=?]", unpublish_course_path(course), count: 0
  end

  test "non-owner instructor sees no publish control on a course they can read" do
    sign_in users(:other_instructor)
    get course_path(courses(:algebra))

    assert_response :success
    assert_select "form[action=?]", unpublish_course_path(courses(:algebra)), count: 0
    assert_select "form[action=?]", publish_course_path(courses(:algebra)), count: 0
  end

  test "publish from the admin modules list returns to the list" do
    sign_in users(:admin)
    post publish_course_path(courses(:draft_course)), params: { return_to: "admin_courses" }

    assert_redirected_to admin_courses_path
    assert courses(:draft_course).reload.published?
  end

  test "unpublish from an edit page returns to that edit page" do
    sign_in users(:admin)
    post unpublish_course_path(courses(:algebra)), params: { return_to: "admin" }
    assert_redirected_to edit_admin_course_path(courses(:algebra))

    sign_in users(:instructor)
    post publish_course_path(courses(:algebra)), params: { return_to: "edit" }
    assert_redirected_to edit_course_path(courses(:algebra))
  end

  test "publish ignores unknown or external return_to values" do
    sign_in users(:instructor)

    [ "https://evil.example/phish", "//evil.example", "admin_lessons", "" ].each do |target|
      post publish_course_path(courses(:draft_course)), params: { return_to: target }
      assert_redirected_to course_path(courses(:draft_course))
    end
  end

  test "owner edit page shows the publish control for the current status" do
    sign_in users(:instructor)

    get edit_course_path(courses(:algebra))
    assert_select "form[action=?] input[name=return_to][value=edit]", unpublish_course_path(courses(:algebra))

    get edit_course_path(courses(:draft_course))
    assert_select "form[action=?] button", publish_course_path(courses(:draft_course)), text: "Publish now"
  end

  test "index card cover images keep the 728x320 upload shape" do
    courses(:algebra).cover_image.attach(io: file_fixture("poster.png").open, filename: "cover.png", content_type: "image/png")

    get courses_path

    assert_response :success
    assert_select "img[class~=?]", "aspect-[728/320]"
    assert_select "img[class~=h-40]", count: 0
  end

  test "show lesson card cover images keep the 728x320 upload shape" do
    lessons(:intro).cover_image.attach(io: file_fixture("poster.png").open, filename: "cover.png", content_type: "image/png")

    get course_path(courses(:algebra))

    assert_response :success
    assert_select "img[class~=?]", "aspect-[728/320]"
    assert_select "img[class~=h-40]", count: 0
  end

  test "course page shows the subject and course breadcrumb" do
    get course_path(courses(:algebra))

    assert_response :success
    assert_select "nav#course-breadcrumb" do
      assert_select "a[href=?]", subject_path(subjects(:math)), text: "Mathematics"
      assert_select "[aria-current='page']", text: "Algebra"
      assert_select "[aria-current='page'] .cb-icon[style*='icons/default/course']"
    end
  end

  test "owner edit page shows subject and course breadcrumb" do
    sign_in users(:instructor)

    get edit_course_path(courses(:algebra))

    assert_response :success
    assert_select "nav#course-breadcrumb" do
      assert_select "a", count: 1
      assert_select "a[href=?]", subject_path(subjects(:math)), text: "Mathematics"
      assert_select "[aria-current='page']", text: "Algebra"
    end
  end

  test "owner edit page has a Danger zone with a Delete button and the course page header has none" do
    course = courses(:algebra)
    sign_in users(:instructor)

    get edit_course_path(course)
    assert_response :success
    assert_select "#course-danger-zone h2", text: "Danger zone"
    assert_select "#course-danger-zone button[data-status-modal-dialog-id-value=delete-course-dialog]", text: "Delete course"
    assert_select "#delete-course-dialog form[action=?] input[name=_method][value=delete]", course_path(course)

    get course_path(course)
    assert_response :success
    assert_select "form[action=?] input[name=_method][value=delete]", course_path(course), count: 0
  end

  test "blocked delete dialog names readable dependant courses but not another instructor's drafts" do
    course = courses(:algebra)
    draft = courses(:other_owner_course)
    draft.update!(published_at: nil)
    CoursePrerequisite.create!(course: draft, prerequisite_course: course)
    sign_in users(:instructor)

    get edit_course_path(course)
    assert_response :success
    assert_select "#delete-course-dialog [data-delete-dialog-body]", text: /require it as a prerequisite \(1 course you can't view\)/
    assert_no_match draft.title, response.body

    draft.update!(published_at: 1.day.ago)
    get edit_course_path(course)
    assert_select "#delete-course-dialog [data-delete-dialog-body]", text: /require it as a prerequisite \(#{draft.title}\)/
  end

  test "owner deletes a course and goes to the catalogue" do
    sign_in users(:instructor)

    assert_difference -> { Course.count }, -1 do
      delete course_path(courses(:draft_course))
    end
    assert_redirected_to courses_path
  end

  test "deleting a course also deletes its lessons, enrolments, student progress, tags and prerequisites" do
    course = courses(:draft_course)
    lesson = Lesson.create!(course: course, title: "Doomed lesson", position: 1)
    enrollment = Enrollment.create!(user: users(:student), course: course)
    progress = enrollment.progresses.create!(lesson: lesson)
    tagging = course.taggings.create!(tag: Tag.create!(name: "Doomed tag", color: "#3b82f6"))
    prerequisite = CoursePrerequisite.create!(course: course, prerequisite_course: courses(:algebra))
    sign_in users(:instructor)

    assert_difference -> { Course.count }, -1 do
      delete course_path(course)
    end
    assert_redirected_to courses_path
    assert_not Lesson.exists?(lesson.id)
    assert_not Enrollment.exists?(enrollment.id)
    assert_not Progress.exists?(progress.id)
    assert_not Tagging.exists?(tagging.id)
    assert_not CoursePrerequisite.exists?(prerequisite.id)
    assert Course.exists?(courses(:algebra).id), "the prerequisite course itself must survive"
    assert User.exists?(users(:student).id), "the student account must survive"
  end

  test "another instructor cannot delete a course they do not own" do
    sign_in users(:other_instructor)

    assert_no_difference -> { Course.count } do
      delete course_path(courses(:draft_course))
    end
    assert_redirected_to root_path
  end

  test "a student cannot delete a course" do
    sign_in users(:student)

    assert_no_difference -> { Course.count } do
      delete course_path(courses(:algebra))
    end
    assert_redirected_to root_path
  end

  test "a guest cannot delete a course" do
    assert_no_difference -> { Course.count } do
      delete course_path(courses(:algebra))
    end
    assert_redirected_to new_user_session_path
  end

  test "blocked course delete returns the owner to the edit page with the reason" do
    course = courses(:algebra)
    CoursePrerequisite.create!(course: courses(:other_owner_course), prerequisite_course: course)
    sign_in users(:instructor)

    assert_no_difference -> { Course.count } do
      delete course_path(course)
    end
    assert_redirected_to edit_course_path(course)
    assert flash[:alert].present?
  end

  test "show gives an enrolled student a link to their next lesson" do
    progresses(:student_intro).update!(status: :completed)
    sign_in users(:student)

    get course_path(courses(:algebra))

    assert_response :success
    assert_select "a[href=?]", course_lesson_path(courses(:algebra), lessons(:advanced)), text: /Continue: Lesson 2 of 2/
  end

  test "show has no continue link for a student who is not enrolled" do
    enrollments(:student_in_algebra).destroy!
    sign_in users(:student)

    get course_path(courses(:algebra))

    assert_response :success
    assert_no_match(/Continue: Lesson/, response.body)
    assert_no_match(/Start: Lesson/, response.body)
  end

  test "new course form starts on slides and the owner can change the course lesson layout" do
    sign_in users(:instructor)

    get new_course_path
    assert_select "select[name='course[lesson_layout]'] option[selected][value='slides']"

    patch course_path(courses(:algebra)), params: { course: { lesson_layout: "page" } }
    assert_equal "page", courses(:algebra).reload.lesson_layout

    patch course_path(courses(:algebra)), params: { course: { lesson_layout: "" } }
    assert_nil courses(:algebra).reload.lesson_layout
  end

  test "new course form rates the course and the owner can change the rating mode" do
    sign_in users(:instructor)

    get new_course_path
    assert_select "select[name='course[rating_mode]'] option[selected][value='course']"

    patch course_path(courses(:algebra)), params: { course: { rating_mode: "both" } }
    assert_equal "both", courses(:algebra).reload.rating_mode
  end

  test "course report shows course and lesson ratings separately in both mode" do
    courses(:algebra).update!(rating_mode: "both")
    CourseRating.create!(user: users(:student), course: courses(:algebra), stars: 3, comment: "Solid course")
    sign_in users(:instructor)

    get report_course_path(courses(:algebra))
    assert_response :success
    assert_match "Course rating", response.body
    assert_match "Lesson rating", response.body
    assert_match "Solid course", response.body
  end
end
