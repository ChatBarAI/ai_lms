# Uploads and resets for the content icons, shown in Site settings → Icons.
#
# One form handles both a single icon (name given) and a bulk upload (each file's name,
# such as quiz.svg, says which icon it replaces). Files are cleaned by SiteIcon on assignment.
class Admin::SiteIconsController < Admin::BaseController
  def create
    files = Array(params[:files]).select { |file| file.respond_to?(:read) }
    return redirect_to_icons(alert: "Choose at least one SVG file to upload.") if files.empty?

    saved = []
    problems = []
    files.each do |file|
      name = params[:name].presence || icon_name_from(file)
      label = file.original_filename.presence || name

      unless SiteIcon::NAMES.include?(name)
        problems << "#{label}: no icon is called “#{name}”."
        next
      end

      icon = SiteIcon.find_or_initialize_by(name:)
      icon.source = read_limited(file)
      if icon.save
        saved << name
      else
        problems << "#{label}: #{icon.errors.full_messages.to_sentence}"
      end
    end

    redirect_to_icons(notice: (saved_notice(saved) if saved.any?), alert: (problems.join(" ") if problems.any?))
  end

  def destroy
    icon = SiteIcon.find_by(name: params[:name])
    icon&.destroy
    redirect_to_icons(notice: "#{params[:name].to_s.humanize} icon reset to the default.")
  end

  private

  # quiz.svg, Quiz.SVG and quiz-feedback.svg map to quiz / quiz / quiz_feedback.
  def icon_name_from(file)
    File.basename(file.original_filename.to_s, ".*").downcase.tr("- ", "__")
  end

  # Reads one byte past the limit, so an oversized file is still reported as too large
  # without loading all of it.
  def read_limited(file)
    file.read(SvgIconSanitizer::MAX_BYTES + 1).to_s.force_encoding(Encoding::UTF_8)
  end

  def saved_notice(names)
    return "#{names.first.humanize} icon updated." if names.one?

    "#{names.size} icons updated: #{names.map(&:humanize).to_sentence}."
  end

  def redirect_to_icons(notice: nil, alert: nil)
    flash[:notice] = notice if notice
    flash[:alert] = alert if alert
    redirect_to edit_admin_site_setting_path(section: "icons", anchor: "icons")
  end
end
