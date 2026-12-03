require "test_helper"

class SiteSettingTest < ActiveSupport::TestCase
  test "current creates a record on first call" do
    SiteSetting.delete_all
    assert_difference -> { SiteSetting.count }, 1 do
      SiteSetting.current
    end
  end

  test "current is idempotent" do
    SiteSetting.current
    assert_no_difference -> { SiteSetting.count } do
      SiteSetting.current
    end
  end

  test "allow_guest_access defaults to true" do
    SiteSetting.delete_all
    assert SiteSetting.current.allow_guest_access?
  end

  test "logo rejects non-image content types" do
    s = SiteSetting.current
    s.logo.attach(io: StringIO.new("x"), filename: "x.txt", content_type: "text/plain")
    assert_not s.valid?
    assert s.errors[:logo].any?
  end

  test "dark background logo rejects non-image content types" do
    s = SiteSetting.current
    s.logo_dark.attach(io: StringIO.new("x"), filename: "x.txt", content_type: "text/plain")
    assert_not s.valid?
    assert s.errors[:logo_dark].any?
  end

  test "normalises legacy flat terminology as English overrides" do
    s = SiteSetting.current
    s.terminology = {
      "lesson_one" => "Module",
      "lesson_other" => "Modules"
    }

    assert s.valid?, s.errors.full_messages.inspect
    assert_equal "Module", s.terminology["en"]["lesson_one"]
    assert_equal "Modules", s.terminology["en"]["lesson_other"]
  end

  test "keeps terminology overrides scoped to their locale" do
    s = SiteSetting.current
    s.update!(terminology: {
      "en" => {
        "lesson_one" => "Module",
        "lesson_other" => "Modules"
      },
      "de" => {
        "lesson_one" => "Modul",
        "lesson_other" => "Module"
      }
    })

    TerminologyApplier.call

    assert_equal "Module", I18n.with_locale(:en) { Lesson.model_name.human(count: 1) }
    assert_equal "Modules", I18n.with_locale(:en) { Lesson.model_name.human(count: 2) }
    assert_equal "Modul", I18n.with_locale(:de) { Lesson.model_name.human(count: 1) }
    assert_equal "Module", I18n.with_locale(:de) { Lesson.model_name.human(count: 2) }
  ensure
    s&.update!(terminology: {})
    TerminologyApplier.call
  end

  test "avatar SDK URLs use the tested defaults when no version is set" do
    s = SiteSetting.new
    assert_equal "https://esm.sh/@anam-ai/js-sdk@4.29.3", s.anam_sdk_url
    assert_equal "https://unpkg.com/@daily-co/daily-js@0.94.0/dist/daily.js", s.daily_sdk_url
  end

  test "avatar SDK URLs use the configured versions" do
    s = SiteSetting.new(anam_sdk_version: " v4.30.0 ", daily_sdk_version: "0.95.0")
    assert_equal "4.30.0", s.anam_sdk_version
    assert_equal "https://esm.sh/@anam-ai/js-sdk@4.30.0", s.anam_sdk_url
    assert_equal "https://unpkg.com/@daily-co/daily-js@0.95.0/dist/daily.js", s.daily_sdk_url
  end

  test "avatar SDK versions must be exact versions" do
    s = SiteSetting.current
    [ "latest", "^4.29.3", "4.29", "4.29.3/../../evil", "https://evil.example/sdk.js" ].each do |value|
      s.anam_sdk_version = value
      refute s.valid?, "#{value.inspect} should be rejected"
      assert_includes s.errors.full_messages, "Anam SDK version must be an exact version like 1.2.3"
    end
    s.anam_sdk_version = ""
    assert_nil s.anam_sdk_version
    assert s.valid?
  end

  test "hidden tab timeout defaults to 30 seconds and accepts 0 to 600" do
    s = SiteSetting.current
    s.ai_tutor_hidden_tab_seconds = nil
    assert_equal 30, s.ai_tutor_hidden_tab_seconds_or_default
    s.ai_tutor_hidden_tab_seconds = 0
    assert s.valid?
    assert_equal 0, s.ai_tutor_hidden_tab_seconds_or_default
    [ -1, 601, 1.5 ].each do |value|
      s.ai_tutor_hidden_tab_seconds = value
      refute s.valid?, "#{value.inspect} should be rejected"
    end
  end
end
