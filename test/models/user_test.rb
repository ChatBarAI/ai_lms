require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test "fixtures load with expected roles" do
    assert users(:admin).admin?
    assert users(:instructor).instructor?
    assert users(:student).student?
  end

  test "requires email" do
    user = User.new(password: generated_password)
    assert_not user.valid?
    assert_includes user.errors[:email], "can't be blank"
  end

  test "role enum default is student" do
    user = User.new(email: "new@example.com", password: generated_password)
    assert user.student?
  end

  test "locale defaults to English" do
    user = User.new(email: "locale@example.com", password: generated_password)
    assert_equal "en", user.locale
  end

  test "allows supported locales" do
    user = User.new(email: "german@example.com", password: generated_password, locale: "de")
    assert user.valid?, user.errors.full_messages.inspect
  end

  test "course locale preferences default to all supported locales" do
    user = User.new(email: "course-locales@example.com", password: generated_password)
    assert_equal %w[en de], user.course_locales
  end

  test "course locale preferences reject unsupported locales" do
    user = User.new(email: "bad-course-locales@example.com", password: generated_password, course_locales: [ "en", "fr" ])
    assert_not user.valid?
    assert_includes user.errors[:course_locales], "contains unsupported locales"
  end

  test "course locale preferences remove blanks and duplicates" do
    user = User.new(email: "clean-course-locales@example.com", password: generated_password, course_locales: [ "", "de", "de" ])
    assert user.valid?, user.errors.full_messages.inspect
    assert_equal [ "de" ], user.course_locales
  end

  test "rejects unsupported locales" do
    user = User.new(email: "invalid-locale@example.com", password: generated_password, locale: "fr")
    assert_not user.valid?
    assert_includes user.errors[:locale], "is not included in the list"
  end

  # --- User.from_kinde ---

  KINDE_USER = {
    email_verified: true,
    id: "kp_test_abc123",
    preferred_email: "sso@example.com",
    first_name: "Test",
    last_name: "User",
    picture: "https://example.com/pic.jpg"
  }.freeze

  test "from_kinde creates a new user with correct attributes" do
    assert_difference -> { User.count }, 1 do
      user = User.from_kinde(KINDE_USER)
      assert user.persisted?, user.errors.full_messages.inspect
      assert_equal "kinde",          user.provider
      assert_equal "kp_test_abc123", user.uid
      assert_equal "sso@example.com", user.email
      assert_equal "Test User",       user.name
    end
  end

  test "from_kinde assigns organisation to new user" do
    org = organizations(:entra_org)
    user = User.from_kinde(KINDE_USER.merge(id: "kp_newuser_001", preferred_email: "newuser@example.com"),
                           organization: org)
    assert_equal org.id, user.organization_id
  end

  test "from_kinde attaches org to existing email/password user with no org" do
    existing = users(:student)
    assert_nil existing.organization_id

    kinde_data = KINDE_USER.merge(preferred_email: existing.email, id: "kp_existing_999")
    org = organizations(:entra_org)
    user = User.from_kinde(kinde_data, organization: org)

    assert_equal existing.id, user.id
    assert_equal org.id, user.reload.organization_id
  end

  test "from_kinde does not reassign user already in a different org" do
    # Put student in acme, try to sign in via entra_org connection
    student = users(:student)
    acme = organizations(:acme)
    student.update!(organization: acme)

    entra = organizations(:entra_org)
    kinde_data = KINDE_USER.merge(preferred_email: student.email, id: "kp_crossorg_888")
    User.from_kinde(kinde_data, organization: entra)

    assert_equal acme.id, student.reload.organization_id, "org should not have been changed"
  end

  test "from_kinde finds existing user by provider+uid, not creating duplicate" do
    # Pre-create user via SSO
    existing = User.from_kinde(KINDE_USER.merge(id: "kp_dup_test", preferred_email: "dup@example.com"))

    assert_no_difference -> { User.count } do
      User.from_kinde(KINDE_USER.merge(id: "kp_dup_test", preferred_email: "dup@example.com"))
    end
  end

  test "from_kinde without org does not touch organisation_id" do
    student = users(:student)
    acme = organizations(:acme)
    student.update!(organization: acme)

    kinde_data = KINDE_USER.merge(preferred_email: student.email, id: "kp_noop_777")
    User.from_kinde(kinde_data)

    assert_equal acme.id, student.reload.organization_id
  end
  test "unverified email cannot link an existing account" do
    user = users(:student)
    assert_raises(ArgumentError) do
      User.from_kinde(KINDE_USER.merge(preferred_email: user.email, email_verified: false))
    end
    assert_nil user.reload.provider
  end

  # --- email verification (account pre-hijacking) ---

  test "from_kinde refuses to link an existing account with an unverified email" do
    user = users(:student)
    user.update_column(:email_verified_at, nil)
    assert_raises(User::UnverifiedEmailLinkError) do
      User.from_kinde(KINDE_USER.merge(preferred_email: user.email, id: "kp_planted_1"))
    end
    assert_nil user.reload.provider
    assert_nil user.uid
  end

  test "from_kinde links an existing account with a verified email" do
    user = users(:student)
    assert user.email_verified?
    linked = User.from_kinde(KINDE_USER.merge(preferred_email: user.email, id: "kp_verified_1"))
    assert_equal user.id, linked.id
    assert_equal [ "kinde", "kp_verified_1" ], [ user.reload.provider, user.uid ]
  end

  test "users created through Kinde or Google sign-in are verified" do
    assert User.from_kinde(KINDE_USER).email_verified?
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "g_verified_1",
                                  info: { email: "google-new@example.com", name: "Google User" })
    assert User.from_omniauth(auth).email_verified?
  end

  test "self-registered accounts start unverified" do
    user = User.create!(email: "self@example.com", password: generated_password)
    assert_not user.email_verified?
  end

  test "completing a password reset verifies the email" do
    user = users(:student)
    user.update_column(:email_verified_at, nil)
    password = generated_password
    assert user.reset_password(password, password)
    assert user.reload.email_verified?
  end

  test "a failed password reset does not persist verification" do
    user = users(:student)
    user.update_column(:email_verified_at, nil)
    assert_not user.reset_password(generated_password, "different")
    assert_not user.reload.email_verified?
  end

  test "changing the email clears verification unless the same save verifies it" do
    user = users(:student)
    user.update!(email: "changed@example.com")
    assert_not user.email_verified?

    user.update!(email: "admin-set@example.com", email_verified_at: Time.current)
    assert user.email_verified?

    user.update!(name: "Renamed")
    assert user.email_verified?
  end

  test "mandatory SSO rejects local passwords and password recovery" do
    user = users(:student)
    password = generated_password
    user.update!(password: password, organization: organizations(:sso_required_org))
    assert_not user.valid_password?(password)
    assert_no_emails { assert_nil user.send_reset_password_instructions }
    assert_includes user.errors[:base], I18n.t("devise.passwords.sso_required")
    assert_not user.reset_password(generated_password, generated_password)
  end

  test "Kinde-linked account without mandatory SSO keeps password sign-in and recovery" do
    user = users(:student)
    password = generated_password
    user.update!(password: password, provider: "kinde", uid: "kp_linked_reset", organization: nil)
    assert user.valid_password?(password)
    assert_emails(1) { user.send_reset_password_instructions }
    assert user.errors.empty?
  end

  test "avatar must be an image" do
    user = users(:student)
    user.avatar.attach(io: StringIO.new("<svg/>"), filename: "a.svg", content_type: "image/svg+xml")

    assert_not user.valid?
    assert user.errors.where(:avatar).any?
  end

  test "every foreign key to users has a User association that handles deletion" do
    handled = User.reflect_on_all_associations(:has_many).reject(&:through_reflection?)
                  .map { |a| [ a.klass.table_name, a.foreign_key.to_s ] }
    connection = ActiveRecord::Base.lease_connection

    connection.tables.each do |table|
      connection.foreign_keys(table).each do |fk|
        next unless fk.to_table == "users" && fk.on_delete.nil?

        assert_includes handled, [ table, fk.column ],
          "#{table}.#{fk.column} references users without a User association, so deleting the user raises a foreign key error"
      end
    end
  end

  test "design revisions block deletion instead of raising a foreign key error" do
    user = users(:other_student)
    material = LessonMaterial.create!(lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Material</body></html>")
    material.material_design_revisions.create!(ai_model_configuration: ai_model_configuration_for_test,
      created_by: user, request: "Improve the layout", status: "failed")

    assert user.deletion_blocked?
    assert_not user.destroy
    assert User.exists?(user.id)
  end

  test "deleting a user keeps their AI model configurations without a creator" do
    user = users(:other_student)
    configuration = ai_model_configuration_for_test(created_by: user)

    assert_not user.deletion_blocked?
    assert user.destroy
    assert_nil configuration.reload.created_by_id
  end

  private

  def ai_model_configuration_for_test(**attributes)
    AiModelConfiguration.create!(name: "Test model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "secret", **attributes)
  end
end
