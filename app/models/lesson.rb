class Lesson < ApplicationRecord
  include TavusConfiguration
  # Display-only metadata fetched from ChatBar; never accepted from form input.
  attr_accessor :cbai_name

  belongs_to :course
  belongs_to :marking_ai_model_configuration,
             class_name: "AiModelConfiguration",
             optional: true,
             inverse_of: :marking_lessons

  has_rich_text :body

  has_many :taggings, as: :taggable, dependent: :destroy
  has_many :tags, through: :taggings

  has_many :questions, -> { order(:position) }, dependent: :destroy
  has_many :ratings, dependent: :destroy
  has_many :progresses, dependent: :destroy
  has_many :question_generation_tasks, dependent: :destroy
  has_many :lesson_materials, -> { order(:position) }, dependent: :destroy

  has_one_attached :intro_video
  validates :intro_video, content_type: %w[video/mp4 video/webm video/ogg],
                          size: { less_than: 100.megabytes }

  has_one_attached :poster_image
  validates :poster_image, content_type: %w[image/png image/jpeg image/webp image/gif],
                           size: { less_than: 5.megabytes }

  has_one_attached :cover_image
  validates :cover_image, content_type: %w[image/png image/jpeg image/webp],
                          size: { less_than: 5.megabytes }

  validates :title, presence: true
  validates :position, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :position, uniqueness: { scope: :course_id }
  validates :pass_mark, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }, allow_nil: true
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :free_text_pass_level, numericality: { only_integer: true, in: 1..10 }
  FREE_TEXT_MARKING_MODES = %w[manual chatbar ai_model].freeze
  validates :free_text_marking_mode, inclusion: { in: FREE_TEXT_MARKING_MODES }, allow_blank: true
  validate :free_text_marking_configuration_is_valid
  validates :synthesia_api_key, length: { maximum: 255 }, allow_blank: true
  validates :heygen_api_key, length: { maximum: 255 }, allow_blank: true
  validates :anam_api_key, length: { maximum: 255 }, allow_blank: true
  validates :anam_persona_id, length: { maximum: 255 }, allow_blank: true

  def effective_pass_mark
    pass_mark.presence || SiteSetting.current.pass_mark
  end

  def public_to_guests?
    published? && course&.access_policy == "free" && course.public_to_guests?
  end

  def required_lesson_materials
    lesson_materials.required_only
  end

  def lesson_materials_complete_for?(enrollment)
    required = required_lesson_materials
    return true if required.empty?
    return false if enrollment.blank?
    acknowledged_ids = LessonMaterialAcknowledgement.where(enrollment_id: enrollment.id, lesson_material_id: required.pluck(:id)).pluck(:lesson_material_id)
    (required.pluck(:id) - acknowledged_ids).empty?
  end

  before_validation :assign_position, on: :create

  CBAI_DISPLAY_MODES = %w[popup drawer inline none].freeze
  validates :cbai_display_mode, inclusion: { in: CBAI_DISPLAY_MODES }, allow_blank: true

  AI_TUTOR_PROVIDERS = %w[chatbar anam tavus custom none].freeze
  validates :ai_tutor_provider, inclusion: { in: AI_TUTOR_PROVIDERS }, allow_blank: true
  CUSTOM_TUTOR_EMBED_TYPES = %w[iframe script].freeze
  validates :custom_tutor_embed_type, inclusion: { in: CUSTOM_TUTOR_EMBED_TYPES }, allow_blank: true
  validates :custom_tutor_embed_script, length: { maximum: 20_000 }, allow_blank: true
  validates :custom_tutor_embed_url, presence: true, if: -> {
    ai_tutor_provider_or_default == "custom" &&
      custom_tutor_embed_type_or_default == "iframe" &&
      cbai_display_mode_or_default != "none"
  }
  validates :custom_tutor_embed_script, presence: true, if: -> {
    ai_tutor_provider_or_default == "custom" &&
      custom_tutor_embed_type_or_default == "script" &&
      cbai_display_mode_or_default != "none"
  }
  validates :custom_tutor_embed_url, format: { with: URI::DEFAULT_PARSER.make_regexp(%w[https]), message: "must be an https URL" }, allow_blank: true

  def custom_tutor_embed_type_or_default
    CUSTOM_TUTOR_EMBED_TYPES.include?(custom_tutor_embed_type) ? custom_tutor_embed_type : "iframe"
  end

  def cbai_display_mode_or_default
    CBAI_DISPLAY_MODES.include?(cbai_display_mode) ? cbai_display_mode : "popup"
  end

  def ai_tutor_provider_or_default
    AI_TUTOR_PROVIDERS.include?(ai_tutor_provider) ? ai_tutor_provider : "chatbar"
  end

  QUIZ_LAYOUTS = %w[scrolling one_at_a_time].freeze
  validates :quiz_layout, inclusion: { in: QUIZ_LAYOUTS }

  def quiz_layout_or_default
    QUIZ_LAYOUTS.include?(quiz_layout) ? quiz_layout : "scrolling"
  end

  MATERIAL_LAYOUTS = %w[stacked scroller].freeze
  validates :material_layout, inclusion: { in: MATERIAL_LAYOUTS }

  def material_layout_or_default
    MATERIAL_LAYOUTS.include?(material_layout) ? material_layout : "stacked"
  end

  # "slides" shows the lesson one step at a time (introduction, each material, quiz, summary) with Previous / Next.
  LESSON_LAYOUTS = %w[page slides].freeze
  validates :lesson_layout, inclusion: { in: LESSON_LAYOUTS }

  def lesson_layout_or_default
    LESSON_LAYOUTS.include?(lesson_layout) ? lesson_layout : "page"
  end

  # The course's layout when it sets one for all its lessons, otherwise the lesson's own.
  def effective_lesson_layout
    lesson_layout_set_by_course? ? course.lesson_layout : lesson_layout_or_default
  end

  def lesson_layout_set_by_course?
    LESSON_LAYOUTS.include?(course&.lesson_layout)
  end

  def slides_layout?
    effective_lesson_layout == "slides"
  end

  # Students rate this lesson only when its course allows lesson ratings and the lesson's own switch is on.
  def lesson_rating_open?
    ratings_enabled? && (course.nil? || course.lesson_ratings_on?)
  end

  DEFAULT_SECTION_ORDER = %w[introduction ai_tutor materials progress quiz_results quiz rating].freeze
  validate :section_order_is_valid

  # Missing sections are appended so existing layouts pick up future additions.
  def effective_section_order
    stored = section_order.is_a?(Array) ? section_order : []
    (stored & DEFAULT_SECTION_ORDER) + (DEFAULT_SECTION_ORDER - stored)
  end

  def cbai_enabled?
    ai_tutor_provider_or_default == "chatbar" &&
      cbai_token.present? &&
      cbai_display_mode_or_default != "none"
  end

  def custom_tutor_enabled?
    return false unless ai_tutor_provider_or_default == "custom"
    return false if cbai_display_mode_or_default == "none"

    if custom_tutor_embed_type_or_default == "script"
      custom_tutor_embed_script.present?
    else
      custom_tutor_embed_url.present?
    end
  end

  def anam_enabled?
    ai_tutor_provider_or_default == "anam" &&
      anam_api_key.present? &&
      anam_persona_id.present? &&
      cbai_display_mode_or_default != "none"
  end

  scope :published, -> { where(published_at: ..Time.current) }
  scope :required_for_completion, -> { published }

  scope :ai_marked, -> { FreeTextMarkingPolicy.ai_marked(self) }
  scope :manually_marked, -> { where.not(id: Lesson.ai_marked.reorder(nil).select(:id)) }

  # Lessons with free-text answers waiting to be marked, most recent first,
  # carrying the pending counts the marking queue shows.
  def self.marking_queue(answers = QuestionAnswer.pending_marking)
    pending = answers
      .group("questions.lesson_id")
      .select(
        "questions.lesson_id",
        "COUNT(*) AS pending_free_text_answers_count",
        "COUNT(DISTINCT question_answers.enrollment_id) AS pending_learners_count",
        "MAX(question_answers.updated_at) AS latest_pending_answer_at"
      )

    joins("INNER JOIN (#{pending.to_sql}) pending_marking ON pending_marking.lesson_id = lessons.id")
      .select(
        "lessons.*",
        "pending_marking.pending_free_text_answers_count",
        "pending_marking.pending_learners_count",
        "pending_marking.latest_pending_answer_at"
      )
      .order("pending_marking.latest_pending_answer_at DESC")
  end

  def published?
    published_at.present? && published_at <= Time.current
  end

  # Kept while the fields it reads are unchanged, so views can ask per answer.
  def marking_policy
    inputs = [ free_text_marking_mode, marking_ai_model_configuration_id, cbai_api_key ]
    @marking_policy = nil unless @marking_policy_inputs == inputs
    @marking_policy_inputs = inputs
    @marking_policy ||= FreeTextMarkingPolicy.new(self)
  end

  def reload(*)
    @marking_policy = nil
    super
  end

  delegate :effective_free_text_marking_mode, :effective_marking_ai_model_configuration,
           :chatbar_marking?, :ai_model_marking?, :ai_marking?, :manual_marking?, to: :marking_policy

  def free_text_questions_missing_expected_answer_count
    questions.free_text.where("COALESCE(correct_answer, '') !~ '[^[:space:]]'").count
  end

  def average_rating
    ratings.average(:stars)&.round(2)
  end

  def attempts_count
    progresses.count
  end

  def completions_count
    progresses.where(status: Progress.statuses[:completed]).count
  end

  def average_score
    progresses.where.not(score: nil).average(:score)&.round(1)
  end

  def pass_rate
    threshold = effective_pass_mark
    scored = progresses.where.not(score: nil)
    total = scored.count
    return 0 if total.zero?
    ((scored.where("score >= ?", threshold).count.to_f / total) * 100).round(1)
  end

  # Returns the subset of questions the student still needs to redo.
  # For multiple-choice/true-false: wrong unless Question#answer_correct?.
  # For free-text: wrong if ai_score is nil (pending) or below free_text_pass_level.
  # Returns all questions when enrollment is blank or has no prior answers.
  def incorrect_questions_for(enrollment)
    all_qs = questions.to_a
    return all_qs if enrollment.blank? || all_qs.empty?

    answers_by_question = QuestionAnswer
      .where(enrollment_id: enrollment.id, question_id: all_qs.map(&:id))
      .index_by(&:question_id)

    return all_qs if answers_by_question.empty?

    all_qs.select do |q|
      qa = answers_by_question[q.id]
      next true if qa.nil?

      if q.free_text?
        qa.ai_score.nil? || qa.ai_score < free_text_pass_level
      else
        !q.answer_correct?(qa.answer_text)
      end
    end
  end

  # In retry mode only save submitted questions so previous correct answers
  # remain untouched; otherwise save all lesson questions.
  def questions_for_submission(submitted_answer_ids:)
    return questions unless retry_incorrect_only? && submitted_answer_ids.any?

    questions.where(id: submitted_answer_ids)
  end

  def persist_submission_answers!(enrollment:, answers:)
    answer_map = answers.to_h.transform_keys(&:to_s)
    submitted_ids = answer_map.keys.map(&:to_i)
    questions_to_save = questions_for_submission(submitted_answer_ids: submitted_ids).to_a

    policy = marking_policy
    questions_to_save.each do |question|
      qa = QuestionAnswer.find_or_initialize_by(enrollment_id: enrollment.id, question_id: question.id)
      qa.answer_text = answer_map[question.id.to_s].to_s.strip
      qa.ai_score = nil
      qa.manual_review = question.free_text? && policy.requires_manual_review?(question)
      qa.ai_confidence = nil
      qa.scoring_error = nil
      qa.scored_at = nil
      qa.save!
    end

    questions_to_save
  end

  private

  def free_text_marking_configuration_is_valid
    return unless new_record? || will_save_change_to_free_text_marking_mode? || will_save_change_to_marking_ai_model_configuration_id?

    marking_policy.validate_configuration
  end

  def section_order_is_valid
    return if section_order.is_a?(Array) &&
      (section_order - DEFAULT_SECTION_ORDER).empty? &&
      section_order.uniq == section_order

    errors.add(:section_order, :invalid)
  end

  def assign_position
    return unless position.blank? && course.present?

    self.position = course.lessons.maximum(:position).to_i + 1
  end
end
