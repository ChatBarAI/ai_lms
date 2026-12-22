class FreeTextMarkingPolicy
  # Which AI models can mark is worked out once per request or job: checking
  # a model is ready means decrypting its API key. Saving a model or the site
  # settings clears it (see .reset_usable_model_ids).
  class Snapshot < ActiveSupport::CurrentAttributes
    attribute :usable_model_ids
  end

  # Ids a lesson in "ai_model" mode can mark with. nil stands for "use the site
  # default" and is included only when that default is itself ready.
  def self.usable_model_ids
    Snapshot.usable_model_ids ||= begin
      ids = AiModelConfiguration.ready_for_marking.map(&:id)
      ids << nil if ids.include?(SiteSetting.current.default_marking_ai_model_configuration_id)
      ids.freeze
    end
  end

  def self.reset_usable_model_ids
    Snapshot.usable_model_ids = nil
  end

  # SQL counterpart of #ai_marking?; keep the two in step.
  def self.ai_marked(scope)
    chatbar = scope.where(free_text_marking_mode: [ nil, "", "chatbar" ])
                   .where("lessons.cbai_api_key ~ '[^[:space:]]'")
    chatbar.or(scope.where(free_text_marking_mode: "ai_model", marking_ai_model_configuration_id: usable_model_ids))
  end

  def initialize(lesson)
    @lesson = lesson
  end

  def effective_free_text_marking_mode
    @lesson.free_text_marking_mode.presence || (@lesson.cbai_api_key.present? ? "chatbar" : "manual")
  end

  def effective_marking_ai_model_configuration
    return @configuration if defined?(@configuration)

    @configuration = if @lesson.marking_ai_model_configuration_id
      @lesson.marking_ai_model_configuration
    else
      SiteSetting.current.default_marking_ai_model_configuration
    end
  end

  def chatbar_marking?
    effective_free_text_marking_mode == "chatbar" && @lesson.cbai_api_key.present?
  end

  def ai_model_marking?
    effective_free_text_marking_mode == "ai_model" &&
      self.class.usable_model_ids.include?(@lesson.marking_ai_model_configuration_id)
  end

  def ai_marking?
    chatbar_marking? || ai_model_marking?
  end

  def manual_marking?
    !ai_marking?
  end

  def requires_manual_review?(question)
    manual_marking? || (ai_model_marking? && question.correct_answer.blank?)
  end

  def review_confidence?(confidence)
    return false unless ai_model_marking?

    minimum = effective_marking_ai_model_configuration.minimum_marking_confidence
    minimum.present? && (confidence.nil? || confidence < minimum)
  end

  def validate_configuration
    if @lesson.free_text_marking_mode == "chatbar" && !chatbar_marking?
      @lesson.errors.add(:free_text_marking_mode, :chatbar_key_required)
    elsif @lesson.free_text_marking_mode == "ai_model" && !ai_model_marking?
      @lesson.errors.add(:free_text_marking_mode, :model_required)
    end
  end
end
