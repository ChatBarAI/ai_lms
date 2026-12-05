class Admin::SiteSettingsController < Admin::BaseController
  before_action :set_site_setting

  SECTION_ATTRIBUTES = {
    "payments" => %i[stripe_secret_key stripe_webhook_secret payments_enabled payment_currency payment_tax_mode payment_tax_behavior payment_seller_name payment_terms_url payment_support_email payment_live_ready],
    "branding" => %i[
      brand_name show_brand_name invert_logo_on_dark logo logo_dark favicon default_meta_card_image
      brand_primary_color
      pwa_screenshot_mobile pwa_screenshot_desktop
    ],
    "general" => %i[
      subjects_enabled allow_guest_access pass_mark
      self_service_sign_up_enabled
      kinde_google_sign_in_enabled
      kinde_microsoft_sign_in_enabled
      kinde_google_jit_provisioning_enabled
      kinde_microsoft_jit_provisioning_enabled
    ],
    "theme" => [ :theme_mode, *SiteSetting::COLOR_FIELDS.reject { |field| field.start_with?("btn_") }.map(&:to_sym) ],
    "buttons" => SiteSetting::COLOR_FIELDS.select { |field| field.start_with?("btn_") }.map(&:to_sym),
    "hero" => %i[hero_content hero_content_format],
    "certificates" => %i[
      certificate_template certificate_heading certificate_body certificate_signatory_name certificate_signatory_title
    ],
    "integration" => %i[
      app_url redis_url mail_delivery_method mailer_sender
      smtp_address smtp_port smtp_domain smtp_username smtp_password
      smtp_authentication smtp_enable_starttls_auto smtp_openssl_verify_mode smtp_ssl smtp_tls
      sendmail_location sendmail_arguments
      anam_sdk_version daily_sdk_version ai_tutor_hidden_tab_seconds
    ],
    "terminology" => []
  }.freeze

  SECTION_TITLES = {
    "payments" => "Payments",
    "branding" => "Branding",
    "general" => "General",
    "theme" => "Theme",
    "buttons" => "Buttons",
    "terminology" => "Terminology",
    "hero" => "Home page hero",
    "certificates" => "Certificates",
    "integration" => "Integration",
    "icons" => "Icons"
  }.freeze

  # Tabs whose forms post to their own controller (Icons → Admin::SiteIconsController),
  # so they can be opened with ?section= but are never saved through #update.
  OWN_FORM_SECTIONS = %w[icons].freeze

  SECTION_ATTACHMENT_PURGE_FLAGS = {
    "branding" => {
      logo: :remove_logo,
      logo_dark: :remove_logo_dark,
      favicon: :remove_favicon,
      default_meta_card_image: :remove_default_meta_card_image,
      pwa_screenshot_mobile: :remove_pwa_screenshot_mobile,
      pwa_screenshot_desktop: :remove_pwa_screenshot_desktop
    },
    "certificates" => {
      certificate_template: :remove_certificate_template
    }
  }.freeze

  PURGEABLE_ATTACHMENTS = SECTION_ATTACHMENT_PURGE_FLAGS.values.flat_map(&:keys).freeze

  def edit
    requested = params[:section].to_s
    @active_section = OWN_FORM_SECTIONS.include?(requested) ? requested : current_section
    @current_base_url = request.base_url
    @redis_info = probe_redis
    @sidekiq_status = SidekiqStatus.current
  end

  def probe_redis
    redis_url = @site_setting.redis_url.presence ||
                 ENV.fetch("REDIS_URL") { "redis://localhost:6379/0" }
    uri = URI.parse(redis_url)
    current_db = uri.path.delete_prefix("/").to_i

    # Connect on DB 0 so INFO keyspace sees all databases regardless of which DB
    # this instance is configured to use.
    base_url = "#{uri.scheme}://#{[ uri.userinfo, uri.host ].compact.join("@")}:#{uri.port}"
    client = Redis.new(url: "#{base_url}/0")
    keyspace = client.info("keyspace")   # { "db0" => "keys=3,...", "db2" => ... }
    client.close

    used_dbs = keyspace.keys.map { |k| k.delete_prefix("db").to_i }.sort
    {
      url: redis_url,
      current_db: current_db,
      used_dbs: used_dbs,
      available_dbs: (0..15).to_a - used_dbs,
      error: nil
    }
  rescue => e
    { url: ENV["REDIS_URL"].presence || "(not set)", current_db: nil, used_dbs: [], available_dbs: [], error: e.message }
  end
  private :probe_redis

  def update
    section = current_section
    permitted_settings = site_setting_params(section)
    redis_url_changed = section == "integration" && permitted_settings.key?(:redis_url) &&
                        permitted_settings[:redis_url].to_s != @site_setting.redis_url.to_s
    purge_requested_attachments(section)

    saved = if section == "payments"
      Payments::UpdateSettings.new.call(@site_setting, permitted_settings)
    elsif section == "integration"
      update_integration(permitted_settings)
    else
      @site_setting.update(permitted_settings)
    end

    if saved
      MailerConfiguration.ensure_fresh! if section == "integration"
      notice = "#{SECTION_TITLES.fetch(section)} settings updated."
      notice += " Restart the web server and Sidekiq for the Redis change to take effect." if redis_url_changed
      if @unverified_sdk_versions.present?
        notice += " Could not reach npm to confirm #{@unverified_sdk_versions.to_sentence}; open a lesson with that tutor to test it."
      end
      redirect_to edit_admin_site_setting_path(anchor: section), notice: notice
    else
      @active_section = section
      @current_base_url = request.base_url
      @redis_info = probe_redis
      @sidekiq_status = SidekiqStatus.current
      render :edit, status: :unprocessable_entity
    end
  end

  private

  # Saves the integration section, refusing SDK versions that npm says don't exist.
  def update_integration(permitted_settings)
    @site_setting.assign_attributes(permitted_settings)
    return false unless @site_setting.valid?

    @unverified_sdk_versions = []
    SiteSetting::SDK_PACKAGES.each do |attribute, sdk|
      version = @site_setting[attribute]
      next if version.blank? || !@site_setting.will_save_change_to_attribute?(attribute)

      case SdkVersionCheck.call(sdk[:package], version)
      when :missing
        @site_setting.errors.add(attribute, "#{version} was not found on npm for #{sdk[:package]}")
      when :unreachable
        @unverified_sdk_versions << "#{sdk[:package]}@#{version}"
      end
    end
    @site_setting.errors.empty? && @site_setting.save
  end

  def set_site_setting
    @site_setting = SiteSetting.current
  end

  def current_section
    requested = params[:section].to_s
    SECTION_ATTRIBUTES.key?(requested) ? requested : "general"
  end

  def site_setting_params(section)
    if section == "terminology"
      params.require(:site_setting).permit(terminology: I18n.available_locales.index_with { SiteSetting::TERMINOLOGY_KEYS })
    else
      permitted = params.require(:site_setting).permit(*SECTION_ATTRIBUTES.fetch(section))
      permitted.delete(:smtp_password) if section == "integration" && permitted[:smtp_password].blank?
      permitted
    end
  end

  def purge_requested_attachments(section)
    flags = SECTION_ATTACHMENT_PURGE_FLAGS.fetch(section, {})
    flags.each do |attachment_name, remove_flag|
      next unless ActiveModel::Type::Boolean.new.cast(params.dig(:site_setting, remove_flag))

      purge_attachment(attachment_name)
    end
  end

  def purge_attachment(attachment_name)
    return unless PURGEABLE_ATTACHMENTS.include?(attachment_name)

    @site_setting.public_send(attachment_name).purge
  end
  private :purge_attachment
end
