require "test_helper"

class SignInRedirectsTest < ActionDispatch::IntegrationTest
  %w[free entitlement_required].each do |access_policy|
    test "student returns to selected #{access_policy} course after password sign in" do
      course = courses(:algebra)
      course.update!(access_policy: access_policy, price_minor: 1000, price_currency: "eur")
      password = generated_password
      student = users(:student)
      student.update!(password: password)

      get course_path(course)
      assert_response :success
      get new_user_session_path

      post user_session_path, params: {
        user: { email: student.email, password: password }
      }

      assert_redirected_to course_path(course)
      assert_nil session["user_return_to"]
    end
  end

  test "admin signs in to admin dashboard when no stored location exists" do
    password = generated_password
    users(:admin).update!(password: password)

    post user_session_path, params: {
      user: { email: users(:admin).email, password: password }
    }

    assert_redirected_to admin_root_path
  end

  test "admin sign in preserves stored location" do
    password = generated_password
    admin = users(:admin)
    admin.update!(password: password)

    get profile_path
    assert_redirected_to new_user_session_path

    post user_session_path, params: {
      user: { email: admin.email, password: password }
    }

    assert_redirected_to profile_path
  end

  test "student signs in to default root when no stored location exists" do
    password = generated_password
    users(:student).update!(password: password)

    post user_session_path, params: {
      user: { email: users(:student).email, password: password }
    }

    assert_redirected_to root_path
  end

  # A click reuses Turbo's hover request, so the server can't tell a hover from a
  # visit when it stores the page to return to. Guests must not prefetch at all.
  test "hover prefetching is off for guests only" do
    get subjects_path
    assert_select "meta[name=turbo-prefetch][content=false]", count: 1

    sign_in users(:student)
    get subjects_path
    assert_select "meta[name=turbo-prefetch]", count: 0
  end

  test "guest denied a paid module's lesson returns to the module page" do
    course = courses(:algebra)
    course.update!(access_policy: "entitlement_required", price_minor: 1000, price_currency: "eur")

    get course_lesson_path(course, lessons(:intro))
    assert_redirected_to new_user_session_path

    sign_in_with_password users(:other_student)
    assert_redirected_to course_path(course)

    follow_redirect!
    assert_response :success
  end

  test "guest denied a paid module's material returns to the module page" do
    course = courses(:algebra)
    material = LessonMaterial.create!(lesson: lessons(:intro), title: "Pre-read", kind: :html, body: "Hi")
    course.update!(access_policy: "entitlement_required", price_minor: 1000, price_currency: "eur")

    get course_lesson_lesson_material_path(course, lessons(:intro), material)
    assert_redirected_to new_user_session_path

    sign_in_with_password users(:other_student)
    assert_redirected_to course_path(course)
  end

  test "denied guest gets the sign-in message in their language" do
    get course_path(courses(:other_owner_course)), headers: { "Accept-Language" => "de" }

    assert_equal "Du musst dich anmelden, bevor du fortfahren kannst.", flash[:alert]
  end

  test "guest denied a free private module's lesson returns to the lesson" do
    lesson_path = course_lesson_path(courses(:other_owner_course), lessons(:physics_lesson))
    get lesson_path

    sign_in_with_password users(:student)

    assert_redirected_to lesson_path
  end

  private

  def sign_in_with_password(user)
    password = generated_password
    user.update!(password: password)
    post user_session_path, params: { user: { email: user.email, password: password } }
  end
end
