require "test_helper"

class Admin::SiteSettingsControllerTest < ActionDispatch::IntegrationTest
  test "non-admin redirected from edit" do
    sign_in users(:instructor)
    get edit_admin_site_setting_path
    assert_redirected_to root_path
  end

  test "admin can edit site setting" do
    sign_in users(:admin)
    get edit_admin_site_setting_path
    assert_response :success
  end

  test "admin can update brand name" do
    sign_in users(:admin)
    patch admin_site_setting_path, params: { section: "branding", site_setting: { brand_name: "New Brand" } }
    assert_equal "New Brand", SiteSetting.current.brand_name
  end

  test "admin can update brand primary color" do
    sign_in users(:admin)
    patch admin_site_setting_path, params: {
      section: "branding",
      site_setting: { brand_primary_color: "#0ea5e9" }
    }

    assert_equal "#0ea5e9", SiteSetting.current.reload.brand_primary_color
  end

  test "admin can upload a logo for dark backgrounds" do
    sign_in users(:admin)
    patch admin_site_setting_path, params: {
      section: "branding",
      site_setting: { logo_dark: fixture_file_upload("poster.png", "image/png") }
    }

    assert_redirected_to edit_admin_site_setting_path(anchor: "branding")
    assert SiteSetting.current.reload.logo_dark.attached?
  end

  test "remove_logo_dark purges only the dark background logo" do
    sign_in users(:admin)
    setting = SiteSetting.current
    setting.logo.attach(io: File.open(file_fixture("poster.png")), filename: "logo-light.png", content_type: "image/png")
    setting.logo_dark.attach(io: File.open(file_fixture("poster.png")), filename: "logo-dark.png", content_type: "image/png")

    patch admin_site_setting_path, params: { section: "branding", site_setting: { remove_logo_dark: "1" } }

    setting.reload
    assert_not setting.logo_dark.attached?
    assert setting.logo.attached?
  end

  test "branding form shows the dark background logo upload" do
    sign_in users(:admin)
    get edit_admin_site_setting_path(section: "branding")

    assert_select "input[type=file][name=?]", "site_setting[logo_dark]"
  end

  test "section update only applies permitted attributes" do
    sign_in users(:admin)
    setting = SiteSetting.current
    original_brand_name = setting.brand_name

    patch admin_site_setting_path, params: {
      section: "integration",
      site_setting: {
        app_url: "https://lms.example.com",
        redis_url: "redis://localhost:6379/2",
        mail_delivery_method: "smtp",
        mailer_sender: "no-reply@lms.example.com",
        smtp_address: "smtp.example.com",
        smtp_port: 587,
        smtp_domain: "lms.example.com",
        smtp_username: "mailer",
        smtp_password: "secret",
        smtp_authentication: "plain",
        smtp_enable_starttls_auto: "1",
        smtp_ssl: "1",
        smtp_tls: "1",
        brand_name: "Should Not Persist"
      }
    }

    setting.reload
    assert_equal "https://lms.example.com", setting.app_url
    assert_equal "redis://localhost:6379/2", setting.redis_url
    assert_equal "smtp", setting.mail_delivery_method
    assert_equal "no-reply@lms.example.com", setting.mailer_sender
    assert_equal "smtp.example.com", setting.smtp_address
    assert_equal 587, setting.smtp_port
    assert_equal "lms.example.com", setting.smtp_domain
    assert_equal "mailer", setting.smtp_username
    assert_equal "secret", setting.smtp_password
    assert_equal "plain", setting.smtp_authentication
    assert_equal true, setting.smtp_enable_starttls_auto
    assert_equal true, setting.smtp_ssl
    assert_equal true, setting.smtp_tls
    assert_equal original_brand_name, setting.brand_name
    assert_redirected_to edit_admin_site_setting_path(anchor: "integration")
  end

  test "blank smtp password keeps the existing password" do
    sign_in users(:admin)
    setting = SiteSetting.current
    setting.update!(
      mail_delivery_method: "smtp",
      smtp_address: "smtp.example.com",
      smtp_password: "existing-secret"
    )

    patch admin_site_setting_path, params: {
      section: "integration",
      site_setting: {
        mail_delivery_method: "smtp",
        smtp_address: "smtp2.example.com",
        smtp_password: ""
      }
    }

    setting.reload
    assert_equal "smtp2.example.com", setting.smtp_address
    assert_equal "existing-secret", setting.smtp_password
  end

  test "terminology section updates locale-specific terminology keys" do
    sign_in users(:admin)

    patch admin_site_setting_path, params: {
      section: "terminology",
      site_setting: {
        terminology: {
          en: {
            lesson_one: "Module",
            lesson_other: "Modules"
          },
          de: {
            lesson_one: "Modul",
            lesson_other: "Module"
          }
        }
      }
    }

    setting = SiteSetting.current
    assert_equal "Module", setting.terminology["en"]["lesson_one"]
    assert_equal "Modules", setting.terminology["en"]["lesson_other"]
    assert_equal "Modul", setting.terminology["de"]["lesson_one"]
    assert_equal "Module", setting.terminology["de"]["lesson_other"]
    assert_redirected_to edit_admin_site_setting_path(anchor: "terminology")
  end

  test "terminology editor keeps original labels and placeholders when terms are overridden" do
    sign_in users(:admin)
    setting = SiteSetting.current
    original_terminology = setting.terminology.deep_dup
    defaults = {
      "en" => %w[Lesson Lessons Course Courses Subject Subjects Quiz Quizzes],
      "de" => %w[Lektion Lektionen Kurs Kurse Fach Fächer Quiz Quizze]
    }
    overrides = defaults.keys.index_with do |locale|
      SiteSetting::TERMINOLOGY_KEYS.index_with { |key| "Custom #{locale} #{key}" }
    end
    setting.update!(terminology: overrides)
    TerminologyApplier.call

    get edit_admin_site_setting_path
    assert_response :success

    defaults.each do |locale, labels|
      SiteSetting::TERMINOLOGY_KEYS.zip(labels).each do |key, label|
        assert_select "#terminology input[name=?]", "site_setting[terminology][#{locale}][#{key}]" do |inputs|
          assert_equal label, inputs.first["placeholder"]
          assert_equal overrides[locale][key], inputs.first["value"]
          if key.end_with?("_one")
            assert_equal label, inputs.first.ancestors("label").first.parent.previous_element.text.strip
          end
        end
        assert_equal overrides[locale][key], I18n.t(TerminologyApplier::OVERRIDABLE.fetch(key).join("."), locale: locale)
      end
    end
  ensure
    setting.update!(terminology: original_terminology) if setting
    TerminologyApplier.call
  end

  test "purge helper ignores unknown attachment names" do
    controller = Admin::SiteSettingsController.new
    controller.instance_variable_set(:@site_setting, SiteSetting.current)

    assert_nothing_raised do
      controller.send(:purge_attachment, :__send__)
      controller.send(:purge_attachment, :destroy)
      controller.send(:purge_attachment, :class)
    end
  end

  test "admin can set avatar SDK versions after npm confirms them" do
    sign_in users(:admin)
    checked = []
    SdkVersionCheck.stub(:call, ->(package, version) { checked << "#{package}@#{version}"; :ok }) do
      patch admin_site_setting_path, params: { section: "integration", site_setting: { anam_sdk_version: "4.30.0", daily_sdk_version: "0.95.0" } }
    end

    assert_redirected_to edit_admin_site_setting_path(anchor: "integration")
    assert_equal %w[@anam-ai/js-sdk@4.30.0 @daily-co/daily-js@0.95.0], checked
    setting = SiteSetting.current.reload
    assert_equal "4.30.0", setting.anam_sdk_version
    assert_equal "0.95.0", setting.daily_sdk_version
  end

  test "avatar SDK version unknown to npm is not saved" do
    sign_in users(:admin)
    SdkVersionCheck.stub(:call, :missing) do
      patch admin_site_setting_path, params: { section: "integration", site_setting: { anam_sdk_version: "9.9.9", app_url: "https://changed.example.com" } }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "9.9.9 was not found on npm for @anam-ai/js-sdk"
    setting = SiteSetting.current.reload
    assert_nil setting.anam_sdk_version
    refute_equal "https://changed.example.com", setting.app_url
  end

  test "avatar SDK version is saved with a warning when npm is unreachable" do
    sign_in users(:admin)
    SdkVersionCheck.stub(:call, :unreachable) do
      patch admin_site_setting_path, params: { section: "integration", site_setting: { daily_sdk_version: "0.95.0" } }
    end

    assert_redirected_to edit_admin_site_setting_path(anchor: "integration")
    assert_equal "0.95.0", SiteSetting.current.reload.daily_sdk_version
    assert_match "Could not reach npm to confirm @daily-co/daily-js@0.95.0", flash[:notice]
  end

  test "unchanged or cleared avatar SDK versions skip the npm check" do
    sign_in users(:admin)
    SiteSetting.current.update!(anam_sdk_version: "4.30.0", daily_sdk_version: "0.95.0")
    SdkVersionCheck.stub(:call, ->(*) { flunk "npm must not be called" }) do
      patch admin_site_setting_path, params: { section: "integration", site_setting: { anam_sdk_version: "4.30.0", daily_sdk_version: "" } }
    end

    assert_redirected_to edit_admin_site_setting_path(anchor: "integration")
    setting = SiteSetting.current.reload
    assert_equal "4.30.0", setting.anam_sdk_version
    assert_nil setting.daily_sdk_version
  end

  test "invalid avatar SDK version format is rejected without calling npm" do
    sign_in users(:admin)
    SdkVersionCheck.stub(:call, ->(*) { flunk "npm must not be called" }) do
      patch admin_site_setting_path, params: { section: "integration", site_setting: { anam_sdk_version: "latest" } }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "Anam SDK version must be an exact version like 1.2.3"
  end

  test "admin can set and clear the hidden tab timeout" do
    sign_in users(:admin)
    patch admin_site_setting_path, params: { section: "integration", site_setting: { ai_tutor_hidden_tab_seconds: "90" } }
    assert_redirected_to edit_admin_site_setting_path(anchor: "integration")
    assert_equal 90, SiteSetting.current.reload.ai_tutor_hidden_tab_seconds

    patch admin_site_setting_path, params: { section: "integration", site_setting: { ai_tutor_hidden_tab_seconds: "" } }
    assert_nil SiteSetting.current.reload.ai_tutor_hidden_tab_seconds
  end

  test "hidden tab timeout out of range is rejected" do
    sign_in users(:admin)
    patch admin_site_setting_path, params: { section: "integration", site_setting: { ai_tutor_hidden_tab_seconds: "601" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "End session after tab hidden must be less than or equal to 600"
  end
end
