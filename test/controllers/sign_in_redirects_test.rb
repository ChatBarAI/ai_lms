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
end
