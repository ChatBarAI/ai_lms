require "test_helper"

class Admin::CertificatesControllerTest < ActionDispatch::IntegrationTest
  test "recipient and course searches ignore case and apply together" do
    sign_in users(:admin)
    match = Certificate.create!(user: users(:student), course: courses(:algebra))
    Certificate.create!(user: users(:other_student), course: courses(:algebra))
    Certificate.create!(user: users(:student), course: courses(:other_owner_course))

    get admin_certificates_path(q: { user_email_or_user_name_i_cont: "STUDENT@EXAMPLE", course_title_i_cont: "aLgEbRa" })

    assert_response :success
    assert_select 'input[name="q[user_email_or_user_name_i_cont]"]'
    assert_select 'input[name="q[course_title_i_cont]"]'
    assert_select "tbody tr", count: 1
    assert_select "tbody td", text: match.token
  end
end
