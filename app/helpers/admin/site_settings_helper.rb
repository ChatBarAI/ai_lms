module Admin::SiteSettingsHelper
  SECTION_NAV_ITEMS = [
    [ "general", "General", "Access and pass mark" ],
    [ "payments", "Payments", "Stripe, access and processing health" ],
    [ "branding", "Branding", "Logo, favicon, brand name" ],
    [ "theme", "Theme", "Mode and base palette" ],
    [ "buttons", "Buttons", "Primary, success, danger" ],
    [ "icons", "Icons", "Replace the app's icons" ],
    [ "terminology", "Terminology", "Rename catalogue items" ],
    [ "hero", "Home hero", "Homepage banner content" ],
    [ "certificates", "Certificates", "Default template and signer" ],
    [ "integration", "Integration", "App URL, email, Redis, jobs" ]
  ].freeze

  # The Icons tab groups the content icons by where they appear. Every SiteIcon::NAMES entry is in exactly one group.
  ICON_GROUPS = {
    "Navigation and people" => %w[navigator subject course lesson learning_path students enrol unenrol purchase],
    "Progress and status" => %w[progress in_progress not_started completed locked prerequisite duration certificate],
    "Quizzes and marking" => %w[quiz quiz_feedback multiple_choice true_false free_text marking rating],
    "Materials" => %w[materials pdf rich_text code embed audio image video video_link google_doc web_page chatbar],
    "Tutor, media and actions" => %w[ai_tutor recording add upload download settings expand chevron_down close]
  }.freeze

  def site_settings_section_nav_items
    SECTION_NAV_ITEMS
  end

  def terminology_default(locale, key)
    # Read translation files independently of the live backend, which includes
    # the overrides being edited. Keep labels stable without changing app terms.
    @terminology_defaults_backend ||= I18n::Backend::Simple.new
    @terminology_defaults_backend.translate(locale, TerminologyApplier::OVERRIDABLE.fetch(key).join("."))
  end

  def site_settings_default_sets
    column_defaults = SiteSetting.column_defaults
    theme_fields = SiteSetting::COLOR_FIELDS.reject { |field| field.start_with?("btn_") }
    button_fields = SiteSetting::COLOR_FIELDS.select { |field| field.start_with?("btn_") }

    {
      "palette" => {
        "theme_mode" => column_defaults["theme_mode"] || "system"
      }.merge(column_defaults.slice(*theme_fields)),
      "buttons" => column_defaults.slice(*button_fields)
    }
  end

  def show_section_errors?(section)
    @site_setting.errors.any? && @active_section.to_s == section.to_s
  end
end
