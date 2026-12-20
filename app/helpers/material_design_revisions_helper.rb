module MaterialDesignRevisionsHelper
  def material_design_revision_status_classes(status)
    case status
    when "ready"
      "bg-green-100 text-green-800"
    when "failed"
      "bg-red-100 text-red-800"
    when "generating"
      "bg-amber-100 text-amber-800"
    when "accepted"
      "bg-indigo-100 text-indigo-800"
    else
      "bg-gray-100 text-gray-700"
    end
  end

  DESIGN_REQUEST_SUGGESTIONS = [
    [ "More visual", "Make it more visual: use icons, cards and clear section headings to break up long text." ],
    [ "Summary box", "Add a short key-takeaways box at the top." ],
    [ "Mobile friendly", "Make sure the layout works well on a phone screen." ],
    [ "Simplify", "Simplify the wording and layout so it is easier to scan." ],
    [ "Accessible", "Improve accessibility: strong colour contrast, descriptive headings and alt text for images." ]
  ].freeze

  # Options for the AI model select; the design-request Stimulus controller
  # shows the selected model's description and pricing from these data attributes.
  def design_model_options(models = AiModelConfiguration.for_design)
    models.map do |model|
      [ model.name, model.id, { data: { description: model.description.to_s.squish.truncate(160),
                                        pricing: design_model_pricing(model) } } ]
    end
  end

  # Token usage and cost for a revision, shown as a hover tip; nil before generation.
  def design_revision_usage(revision)
    return unless revision.input_tokens.present? || revision.output_tokens.present?

    cost = number_with_precision(revision.estimated_cost_cents, precision: 4, strip_insignificant_zeros: true)
    "#{number_with_delimiter(revision.input_tokens.to_i)} input + " \
      "#{number_with_delimiter(revision.output_tokens.to_i)} output tokens · Estimated API cost: #{cost}¢"
  end

  def design_model_pricing(model)
    input = model.input_cost_cents_per_million_tokens.to_d
    output = model.output_cost_cents_per_million_tokens.to_d
    return "" unless input.positive? || output.positive?

    rates = [ input, output ].map { |rate| number_with_precision(rate, precision: 4, strip_insignificant_zeros: true) }
    "#{rates[0]}¢ in / #{rates[1]}¢ out per 1M tokens"
  end
end
