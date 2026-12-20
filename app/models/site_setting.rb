class SiteSetting < ApplicationRecord
  belongs_to :default_marking_ai_model_configuration,
             class_name: "AiModelConfiguration",
             optional: true,
             inverse_of: :default_marking_site_settings

  encrypts :stripe_secret_key, :stripe_webhook_secret, :stripe_account_id
  validates :stripe_secret_key, format: { with: /\A(?:sk|rk)_(?:test|live)_[A-Za-z0-9]+\z/ }, allow_blank: true
  validates :stripe_webhook_secret, format: { with: /\Awhsec_[A-Za-z0-9]+\z/ }, allow_blank: true
  validates :stripe_account_id, format: { with: /\Aacct_[A-Za-z0-9]+\z/ }, allow_blank: true

  validates :payment_currency, inclusion: { in: Payments::Currency::RULES.keys }
  validates :payment_tax_mode, inclusion: { in: %w[unconfigured automatic exempt] }
  validates :payment_tax_behavior, inclusion: { in: %w[inclusive exclusive] }
  validates :payment_support_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :payment_terms_url, format: { with: %r{\Ahttps://[^\s]+\z} }, allow_blank: true

  has_one_attached :logo
  has_one_attached :logo_dark
  has_one_attached :favicon
  has_one_attached :default_meta_card_image
  has_one_attached :pwa_screenshot_mobile
  has_one_attached :pwa_screenshot_desktop
  has_one_attached :certificate_template

  validates :logo, content_type: %w[image/png image/jpeg image/svg+xml image/webp],
                   size: { less_than: 2.megabytes }
  validates :logo_dark, content_type: %w[image/png image/jpeg image/svg+xml image/webp],
                        size: { less_than: 2.megabytes }
  validates :favicon, content_type: %w[image/png image/svg+xml image/webp],
                      size: { less_than: 1.megabyte }
  validates :default_meta_card_image, content_type: %w[image/png image/jpeg image/webp],
                                      size: { less_than: 5.megabytes }
  validates :pwa_screenshot_mobile, content_type: %w[image/png image/jpeg image/webp],
                                    size: { less_than: 8.megabytes }
  validates :pwa_screenshot_desktop, content_type: %w[image/png image/jpeg image/webp],
                                     size: { less_than: 8.megabytes }
  validates :certificate_template, content_type: %w[image/png image/jpeg],
                                   size: { less_than: 10.megabytes }
  validates :pass_mark, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :app_url, format: { with: /\Ahttps?:\/\/.+\z/, message: "must start with http:// or https://" }, allow_blank: true
  validates :redis_url, format: { with: /\Aredis(?:s)?:\/\/.+\z/, message: "must start with redis:// or rediss://" }, allow_blank: true

  # Browser SDKs for the avatar tutors. Defaults are the versions the tutor code was
  # tested against; admins can override them under Integration to try another release.
  SDK_PACKAGES = {
    "anam_sdk_version" => { package: "@anam-ai/js-sdk", default: "4.29.3", label: "Anam SDK version" },
    "daily_sdk_version" => { package: "@daily-co/daily-js", default: "0.94.0", label: "Daily SDK version" }
  }.freeze
  SDK_VERSION_FORMAT = /\A\d+\.\d+\.\d+\z/

  normalizes :anam_sdk_version, :daily_sdk_version, with: ->(value) { value.to_s.strip.delete_prefix("v").presence }
  validates(*SDK_PACKAGES.keys, format: { with: SDK_VERSION_FORMAT, message: "must be an exact version like 1.2.3" }, allow_blank: true)

  # How long an avatar tutor stays connected (microphone muted) after its tab is hidden.
  DEFAULT_AI_TUTOR_HIDDEN_TAB_SECONDS = 30
  MAX_AI_TUTOR_HIDDEN_TAB_SECONDS = 600
  validates :ai_tutor_hidden_tab_seconds,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_AI_TUTOR_HIDDEN_TAB_SECONDS },
            allow_nil: true

  MAIL_DELIVERY_METHODS = %w[sendmail smtp].freeze
  SMTP_AUTHENTICATION_METHODS = %w[plain login cram_md5].freeze
  SMTP_OPENSSL_VERIFY_MODES = %w[none peer].freeze

  validates :mail_delivery_method, inclusion: { in: MAIL_DELIVERY_METHODS }, allow_blank: true
  validates :mailer_sender,
            format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be a valid email address" },
            allow_blank: true
  validates :smtp_port,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 65_535 },
            allow_blank: true
  validates :smtp_authentication, inclusion: { in: SMTP_AUTHENTICATION_METHODS }, allow_blank: true
  validates :smtp_openssl_verify_mode, inclusion: { in: SMTP_OPENSSL_VERIFY_MODES }, allow_blank: true
  validate :smtp_address_available_when_smtp_selected

  HERO_CONTENT_FORMATS = %w[markdown html].freeze

  validates :hero_content_format, inclusion: { in: HERO_CONTENT_FORMATS }

  THEME_MODES = %w[system light dark].freeze
  COLOR_FIELDS = %w[
    page_bg_light page_fg_light nav_bg_light nav_fg_light admin_nav_bg_light admin_nav_fg_light
    card_bg_light card_bg_dark lead_accent_light lead_accent_dark
    page_bg_dark page_fg_dark nav_bg_dark nav_fg_dark admin_nav_bg_dark admin_nav_fg_dark btn_primary_bg_light btn_primary_fg_light btn_primary_bg_dark btn_primary_fg_dark
    btn_success_bg_light btn_success_fg_light btn_success_bg_dark btn_success_fg_dark
    btn_danger_bg_light btn_danger_fg_light btn_danger_bg_dark btn_danger_fg_dark  ].freeze

  validates :theme_mode, inclusion: { in: THEME_MODES }
  validates(*COLOR_FIELDS, format: { with: /\A#[0-9a-fA-F]{6}\z/, message: "must be a hex colour like #1f2937" }, allow_blank: true)
  validates :brand_primary_color,
            format: { with: /\A#[0-9a-fA-F]{6}\z/, message: "must be a hex colour like #1f2937" },
            allow_blank: true,
            if: -> { has_attribute?(:brand_primary_color) }

  TERMINOLOGY_KEYS = TerminologyApplier::OVERRIDABLE.keys.freeze
  TERMINOLOGY_LOCALES = -> { I18n.available_locales.map(&:to_s) }

  validate :terminology_keys_whitelisted
  validate :default_marking_model_is_enabled, if: :will_save_change_to_default_marking_ai_model_configuration_id?
  before_validation :normalise_terminology

  after_commit :reapply_terminology
  after_commit { FreeTextMarkingPolicy.reset_usable_model_ids }
  # Payment configuration is snapshotted per request/job; never serve it stale after a change.
  after_save { Payments::Configuration.reset! }
  after_rollback { Payments::Configuration.reset! }

  def self.current
    first_or_create!(brand_name: "ChatBar AI Learn", pass_mark: 70)
  end

  def kinde_jit_provisioning_enabled_for?(provider)
    case provider.to_s
    when "google"
      kinde_google_jit_provisioning_enabled?
    when "microsoft"
      kinde_microsoft_jit_provisioning_enabled?
    else
      false
    end
  end

  def kinde_provider_sign_in_enabled?(provider)
    case provider.to_s
    when "google"
      kinde_google_sign_in_enabled?
    when "microsoft"
      kinde_microsoft_sign_in_enabled?
    else
      true
    end
  end

  def sdk_version(attribute)
    self[attribute].presence || SDK_PACKAGES.fetch(attribute.to_s).fetch(:default)
  end

  def ai_tutor_hidden_tab_seconds_or_default
    ai_tutor_hidden_tab_seconds || DEFAULT_AI_TUTOR_HIDDEN_TAB_SECONDS
  end

  def anam_sdk_url
    "https://esm.sh/@anam-ai/js-sdk@#{sdk_version(:anam_sdk_version)}"
  end

  def daily_sdk_url
    "https://unpkg.com/@daily-co/daily-js@#{sdk_version(:daily_sdk_version)}/dist/daily.js"
  end

  def terminology_for(locale)
    normalised_terminology.fetch(locale.to_s, {})
  end

  private

  def normalise_terminology
    self.terminology = normalised_terminology
  end

  def terminology_keys_whitelisted
    return if terminology.blank?

    raw = (terminology || {}).to_h.deep_stringify_keys
    if flat_terminology?(raw)
      unknown = raw.keys - TERMINOLOGY_KEYS
      errors.add(:terminology, "contains unknown keys: #{unknown.join(', ')}") if unknown.any?
      return
    end

    unknown_locales = raw.keys - TERMINOLOGY_LOCALES.call
    errors.add(:terminology, "contains unknown locales: #{unknown_locales.join(', ')}") if unknown_locales.any?

    raw.each do |locale, locale_terms|
      next unless TERMINOLOGY_LOCALES.call.include?(locale)

      unknown = (locale_terms || {}).to_h.keys.map(&:to_s) - TERMINOLOGY_KEYS
      errors.add(:terminology, "contains unknown keys for #{locale}: #{unknown.join(', ')}") if unknown.any?
    end
  end

  def reapply_terminology
    TerminologyApplier.call
  end

  def normalised_terminology
    raw = (terminology || {}).to_h.deep_stringify_keys
    raw = { I18n.default_locale.to_s => raw } if flat_terminology?(raw)

    raw.slice(*TERMINOLOGY_LOCALES.call).each_with_object({}) do |(locale, locale_terms), result|
      cleaned = (locale_terms || {}).to_h.deep_stringify_keys
        .slice(*TERMINOLOGY_KEYS)
        .transform_values { |v| v.to_s.strip }
        .reject { |_, v| v.blank? }
      result[locale] = cleaned if cleaned.any?
    end
  end

  def flat_terminology?(hash)
    (hash.keys & TERMINOLOGY_KEYS).any?
  end

  def smtp_address_available_when_smtp_selected
    return unless mail_delivery_method == "smtp"
    return if smtp_address.present? || ENV["SMTP_ADDRESS"].present?

    errors.add(:smtp_address, "is required when SMTP delivery is selected")
  end

  def default_marking_model_is_enabled
    return if default_marking_ai_model_configuration_id.nil? || default_marking_ai_model_configuration&.marking_ready?

    errors.add(:default_marking_ai_model_configuration, :not_ready)
  end
end
