require "test_helper"
require "csv"

class Admin::UsersControllerTest < ActionDispatch::IntegrationTest
  test "admin can open CSV import and upload accounts" do
    sign_in users(:admin)
    get import_admin_users_path
    assert_response :success
    assert_select "input[type=file][name=file]"

    Tempfile.create([ "accounts", ".csv" ]) do |file|
      file.write("email,full_name\nimported@example.com,Imported User\n")
      file.flush
      upload = Rack::Test::UploadedFile.new(file.path, "text/csv")
      assert_no_emails do
        assert_difference -> { User.count }, 1 do
          post import_admin_users_path, params: { file: upload }
        end
      end
    end
    assert_redirected_to admin_users_path
    assert_match "1 accounts created", flash[:notice]
    assert User.find_by!(email: "imported@example.com").student?
  end

  test "admin sees CSV upload errors" do
    sign_in users(:admin)
    assert_no_difference -> { User.count } do
      post import_admin_users_path
    end
    assert_response :unprocessable_entity
    assert_match "Choose a CSV file", response.body
  end

  test "CSV import requires an admin" do
    get import_admin_users_path
    assert_redirected_to new_user_session_path
    sign_in users(:instructor)
    get import_admin_users_path
    assert_redirected_to root_path
    assert_no_difference -> { User.count } do
      post import_admin_users_path
    end
    assert_redirected_to root_path
  end

  test "non-admin is redirected" do
    sign_in users(:instructor)
    get admin_users_path
    assert_redirected_to root_path
  end

  test "admin can list users" do
    sign_in users(:admin)
    get admin_users_path
    assert_response :success
    assert_match "student@example.com", response.body
  end

  test "admin can filter by search term, role and organization" do
    sign_in users(:admin)
    users(:student).update!(organization: organizations(:acme))

    get admin_users_path(q: { email_or_name_i_cont: "STUDENT", role_eq: User.roles[:student], organization_id_eq: organizations(:acme).id })
    assert_response :success
    assert_match "student@example.com", response.body
    assert_no_match "instructor@example.com", response.body
  end

  test "mixed-case name searches filter both the user list and its CSV export" do
    sign_in users(:admin)
    get admin_users_path(q: { email_or_name_i_cont: "sTuDeNt oNe" })

    assert_response :success
    assert_select 'input[name="q[email_or_name_i_cont]"]'
    assert_select "tbody tr", count: 1
    assert_select "tbody a", text: users(:student).email

    export_link = css_select("a").find { |link| link.text == "Export CSV" }
    get export_link["href"]
    assert_response :success
    assert_equal [ users(:student).email ], CSV.parse(response.body, headers: true)["email"]
  end

  test "admin can sort users (smoke test for each sort key)" do
    sign_in users(:admin)
    %w[email name last_sign_in_at role].each do |key|
      get admin_users_path(q: { s: "#{key} asc" })
      assert_response :success, "sort=#{key} failed"
    end
  end

  test "admin can view a user dossier" do
    sign_in users(:admin)
    get admin_user_path(users(:student))
    assert_response :success
    assert_match "student@example.com", response.body
  end

  test "admin user dossier lists course ratings with lesson ratings" do
    CourseRating.create!(user: users(:student), course: courses(:algebra), stars: 4)
    sign_in users(:admin)
    get admin_user_path(users(:student))
    assert_response :success
    assert_select "a[href=?]", admin_course_path(courses(:algebra)), text: "Algebra"
    assert_match "4★", response.body
  end

  test "admin can create a user" do
    sign_in users(:admin)
    assert_difference -> { User.count }, 1 do
      post admin_users_path, params: {
        user: { email: "new@example.com", name: "New", role: "student", password: generated_password }
      }
    end
    assert User.find_by!(email: "new@example.com").email_verified?
  end

  test "an email set by an admin stays verified" do
    sign_in users(:admin)
    student = users(:student)
    student.update_column(:email_verified_at, nil)
    patch admin_user_path(student), params: { user: { email: "admin-chosen@example.com", password: "" } }
    assert_redirected_to admin_user_path(student)
    assert_equal "admin-chosen@example.com", student.reload.email
    assert student.email_verified?
  end

  test "admin sees errors when creating a user without a password" do
    sign_in users(:admin)

    assert_no_difference -> { User.count } do
      post admin_users_path, params: {
        user: { email: "no-password@example.com", name: "No Password", role: "student", password: "" }
      }
    end

    assert_response :unprocessable_entity
    body = CGI.unescapeHTML(response.body)
    assert_includes body, "Password can't be blank"
    assert_includes body, "no-password@example.com"
    assert_includes body, "No Password"
  end

  test "admin can update a user without changing password when blank" do
    sign_in users(:admin)
    digest = users(:student).encrypted_password
    patch admin_user_path(users(:student)), params: { user: { name: "Renamed", password: "" } }
    assert_redirected_to admin_user_path(users(:student))
    assert_equal "Renamed", users(:student).reload.name
    assert_equal digest, users(:student).encrypted_password
  end

  test "admin cannot delete themselves" do
    sign_in users(:admin)
    assert_no_difference -> { User.count } do
      delete admin_user_path(users(:admin))
    end
    assert_redirected_to admin_users_path
  end

  test "admin can delete another user" do
    sign_in users(:admin)
    assert_difference -> { User.count }, -1 do
      delete admin_user_path(users(:other_student))
    end
  end

  [ false, true ].each do |revoked|
    test "admin deletes a user with a #{revoked ? 'revoked' : 'active'} certificate" do
      sign_in users(:admin)
      user = users(:other_student)
      certificate = Certificate.create!(user: user, course: courses(:algebra), revoked_at: revoked ? Time.current : nil)
      other_certificate = Certificate.create!(user: users(:student), course: courses(:algebra))

      assert_difference -> { User.count }, -1 do
        assert_difference -> { Certificate.count }, -1 do
          delete admin_user_path(user)
        end
      end

      assert_redirected_to admin_users_path
      assert_not Certificate.exists?(certificate.id)
      assert Certificate.exists?(other_certificate.id)
    end
  end

  test "account deletion requires confirmation in the styled warning dialog" do
    sign_in users(:admin)
    user = users(:other_student)
    get admin_user_path(user)

    assert_response :success
    assert_select "button[type=button][data-status-modal-dialog-id-value='delete-account-#{user.id}']", text: "Delete"
    assert_select "#delete-account-#{user.id}[role=dialog][aria-hidden=true]" do
      assert_select "p", text: I18n.t("account_deletion.warning")
      assert_select "p", text: /certificates/i, count: 0
      assert_select "form[action='#{admin_user_path(user)}']" do
        assert_select "input[name=_method][value=delete]"
        assert_select "button[type=submit]", text: I18n.t("account_deletion.confirm")
      end
      assert_select "button[data-dialog-target=closeButton]", text: I18n.t("account_deletion.cancel")
    end
  end

  [ false, true ].each do |revoked|
    test "account deletion warns about #{revoked ? 'revoked' : 'active'} certificates" do
      sign_in users(:admin)
      user = users(:other_student)
      Certificate.create!(user: user, course: courses(:algebra), revoked_at: revoked ? Time.current : nil)

      get admin_user_path(user)

      assert_select "#delete-account-#{user.id} p", text: I18n.t("account_deletion.warning_with_certificates")
    end
  end

  test "admin can force-enrol a user in a course" do
    sign_in users(:admin)
    assert_difference -> { Enrollment.count }, 1 do
      post enroll_admin_user_path(users(:other_student)),
           params: { course_id: courses(:algebra).id }
    end
    assert_redirected_to admin_user_path(users(:other_student))
  end

  test "force-enrolment is idempotent" do
    sign_in users(:admin)
    assert_no_difference -> { Enrollment.count } do
      post enroll_admin_user_path(users(:student)),
           params: { course_id: courses(:algebra).id }
    end
  end

  test "admin can send a password reset email" do
    users(:student).update!(sign_in_count: 1)
    sign_in users(:admin)
    assert_emails 1 do
      post reset_password_admin_user_path(users(:student))
    end
    assert_redirected_to admin_user_path(users(:student))
    assert_equal "Password reset email sent to #{users(:student).email}.", flash[:notice]
  end

  test "admin can send password setup to a user who has never signed in" do
    sign_in users(:admin)
    user = users(:student)
    user.update!(sign_in_count: 0)
    get admin_user_path(user)
    assert_select "button", text: "Send password setup"
    assert_emails 1 do
      post reset_password_admin_user_path(user)
    end
    assert_equal "Password setup email sent to #{user.email}.", flash[:notice]
  end

  test "admin can send a password reset to a Kinde-linked user" do
    user = users(:student)
    user.update!(sign_in_count: 1, provider: "kinde", uid: "kp_admin_reset", organization: nil)
    sign_in users(:admin)
    assert_emails 1 do
      post reset_password_admin_user_path(user)
    end
    assert_equal "Password reset email sent to #{user.email}.", flash[:notice]
  end

  test "admin is warned instead of told an email was sent for a mandatory-SSO user" do
    user = users(:student)
    user.update!(organization: organizations(:sso_required_org))
    sign_in users(:admin)
    assert_no_emails do
      post reset_password_admin_user_path(user)
    end
    assert_redirected_to admin_user_path(user)
    assert_nil flash[:notice]
    assert_match "No email sent. #{user.email} belongs to Locked Corp, which requires single sign-on", flash[:alert]
  end

  test "admin SSO reset warning follows the admin's language" do
    user = users(:student)
    user.update!(organization: organizations(:sso_required_org))
    users(:admin).update!(locale: "de")
    sign_in users(:admin)
    post reset_password_admin_user_path(user)
    assert_match "Keine E-Mail gesendet. #{user.email} gehört zu Locked Corp.", flash[:alert]
  end

  test "admin password reset notice follows the admin's language" do
    users(:student).update!(sign_in_count: 1)
    users(:admin).update!(locale: "de")
    sign_in users(:admin)
    post reset_password_admin_user_path(users(:student))
    assert_equal "E-Mail zum Zurücksetzen des Passworts an #{users(:student).email} gesendet.", flash[:notice]
  end

  test "admin sees an error when a password reset email cannot be sent" do
    sign_in users(:admin)
    user = users(:student)

    delivery_failure = ->(*) do
      raise Mail::Sendmail::DeliveryError, "Delivery failed with exitstatus 1"
    end

    user.stub(:send_reset_password_instructions, delivery_failure) do
      User.stub(:find, user) do
        assert_no_emails do
          post reset_password_admin_user_path(user)
        end
      end
    end

    assert_redirected_to admin_user_path(user)
    assert_equal "The password reset email could not be sent. Check the email settings and server logs, then try again.",
                 flash[:alert]
  end

  test "admin can export users as CSV" do
    sign_in users(:admin)
    SiteSetting.current.update!(brand_name: "Acme Learning")

    student = users(:student)
    student.update!(
      sign_in_count: 7,
      last_sign_in_at: 2.days.ago,
      current_sign_in_ip: "203.0.113.10"
    )

    enrollment = enrollments(:student_in_algebra)
    intro_lesson = lessons(:intro)
    second_lesson = lessons(:advanced)
    third_lesson = lessons(:draft_lesson)

    Progress.find_or_create_by!(enrollment: enrollment, lesson: second_lesson) do |p|
      p.status = :completed
      p.score = 80
      p.updated_at = 1.day.ago
    end

    progresses(:student_intro).update!(status: :in_progress, score: 60, updated_at: 3.days.ago)

    not_started_progress = Progress.find_or_create_by!(enrollment: enrollment, lesson: third_lesson)
    not_started_progress.update!(status: :not_started, score: nil, updated_at: 4.days.ago)

    Certificate.find_or_create_by!(user: student, course: courses(:algebra))

    get export_admin_users_path(format: :csv)

    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_includes response.headers["Content-Disposition"], "acme-learning-users-#{Date.current}.csv"

    csv = CSV.parse(response.body, headers: true)
    headers = csv.headers

    assert_includes headers, "in_progress_lessons"
    assert_includes headers, "not_started_lessons"
    assert_includes headers, "total_lessons_attempted"
    assert_includes headers, "certificates_earned"
    assert_includes headers, "days_since_last_activity"
    assert_includes headers, "active_last_30_days"

    row = csv.find { |r| r["email"] == "student@example.com" }
    assert_not_nil row
    assert_equal "1", row["enrollments"]
    assert_equal "1", row["completed_lessons"]
    assert_equal "1", row["in_progress_lessons"]
    assert_equal "1", row["not_started_lessons"]
    assert_equal "3", row["total_lessons_attempted"]
    assert_equal "70.0", row["avg_score"]
    assert_equal "80.0", row["highest_score"]
    assert_equal "60.0", row["lowest_score"]
    assert_equal "1", row["certificates_earned"]
    assert_equal "1", row["ratings_given"]
    assert_equal "5.0", row["avg_rating_given"]
    assert_equal "0", row["course_ratings_given"]
    assert_nil row["avg_course_rating_given"]
    assert_equal "7", row["sign_in_count"]
    assert_equal "203.0.113.10", row["current_sign_in_ip"]
    assert_equal "true", row["active_last_30_days"]
    assert row["last_sign_in_at"].present?
    assert row["last_activity_at"].present?
    assert row["created_at"].present?
  end

  test "export CSV respects filters" do
    sign_in users(:admin)

    get export_admin_users_path(format: :csv, q: { role_eq: User.roles[:instructor] })

    assert_response :success
    csv = CSV.parse(response.body, headers: true)

    assert csv.any?
    assert csv.all? { |r| r["role"] == "instructor" }
  end
end
