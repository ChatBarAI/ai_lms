module TavusConfiguration
  extend ActiveSupport::Concern

  included do
    encrypts :tavus_api_key

    validates :tavus_api_key, :tavus_persona_id, :tavus_replica_id, length: { maximum: 255 }, allow_blank: true
    validates :tavus_context, length: { maximum: 10_000 }, allow_blank: true
    validates :tavus_api_key, :tavus_persona_id, presence: true, if: :tavus_selected?
  end

  def tavus_selected?
    ai_tutor_provider_or_default == "tavus"
  end

  def tavus_enabled?
    tavus_selected? && tavus_api_key.present? && tavus_persona_id.present? &&
      cbai_display_mode_or_default != "none"
  end
end
