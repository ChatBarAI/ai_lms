# An admin's replacement for one of the content icons (see ContentIconsHelper).
#
# Assign the uploaded markup to `source`; it is cleaned by SvgIconSanitizer before it is
# stored in `svg`, and a file that cannot be cleaned becomes a validation error (on :base,
# so its message reads on its own).
# Only the cleaned markup is ever stored or served (by SiteIconsController).
class SiteIcon < ApplicationRecord
  # Every icon the app draws. Each has a default file at app/assets/images/icons/default/<name>.svg.
  NAMES = %w[
    navigator students enrol unenrol purchase
    subject course lesson learning_path prerequisite locked completed in_progress not_started
    quiz quiz_feedback multiple_choice true_false free_text marking certificate
    materials pdf rich_text code embed audio image video video_link google_doc web_page chatbar
    ai_tutor add upload download recording settings rating progress duration expand chevron_down close
  ].freeze

  attr_reader :source

  validates :name, presence: true, inclusion: { in: NAMES }, uniqueness: true
  validates :svg, presence: true, unless: -> { @source_error }
  validate :source_was_clean

  # Cleans `raw` straight away, so `svg` holds the result before validation runs.
  def source=(raw)
    @source = raw
    @source_error = nil
    self.svg = SvgIconSanitizer.call(raw)
  rescue SvgIconSanitizer::Invalid => e
    @source_error = e.message
    self.svg = nil
  end

  # name => updated_at for every uploaded icon, used to build cache-busting URLs.
  def self.versions
    pluck(:name, :updated_at).to_h
  end

  private

  def source_was_clean
    errors.add(:base, @source_error) if @source_error
  end
end
