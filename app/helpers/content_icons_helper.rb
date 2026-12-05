# Content-type icons (quiz, lesson, materials, ...) rendered from SVG files with a CSS mask.
#
# The file only supplies the shape; the colour comes from `currentColor` via the `.cb-icon`
# class, so icons follow text and theme colours. Because the SVG is never inlined, an
# uploaded replacement file cannot run script.
#
# Defaults live in app/assets/images/icons/default/<name>.svg. An admin's upload (SiteIcon)
# replaces the default; every icon URL is resolved through `content_icon_url`.
module ContentIconsHelper
  CONTENT_ICONS = SiteIcon::NAMES

  LESSON_MATERIAL_ICONS = {
    "pdf" => "pdf",
    "html" => "rich_text",
    "raw_html" => "code",
    "raw_html_iframe" => "embed",
    "audio_upload" => "audio",
    "audio_url" => "audio",
    "image_upload" => "image",
    "video_upload" => "video",
    "video_url" => "video_link",
    "google_doc" => "google_doc",
    "web_page" => "web_page",
    "chatbar" => "chatbar"
  }.freeze

  QUESTION_KIND_ICONS = {
    "multiple_choice" => "multiple_choice",
    "true_false" => "true_false",
    "free_text" => "free_text"
  }.freeze

  # With a label the icon is announced as an image; without one it is decorative.
  def content_icon(name, label: nil, size_class: "h-5 w-5", class_name: nil)
    a11y = label ? { role: "img", "aria-label": label } : { "aria-hidden": "true" }
    tag.span(
      class: [ "cb-icon", size_class, class_name ].compact.join(" "),
      style: "--cb-icon: url(#{content_icon_url(name)})",
      **a11y
    )
  end

  # The uploaded replacement if there is one (its URL changes when it is replaced), else the default file.
  def content_icon_url(name)
    name = name.to_s
    raise ArgumentError, "Unknown content icon: #{name}" unless CONTENT_ICONS.include?(name)

    if (updated_at = site_icon_versions[name])
      site_icon_path(name, v: (updated_at.to_f * 1000).to_i)
    else
      image_path("icons/default/#{name}.svg")
    end
  end

  def lesson_material_icon(material, **options)
    content_icon(LESSON_MATERIAL_ICONS.fetch(material.kind.to_s), **options)
  end

  def question_kind_icon(question, **options)
    content_icon(QUESTION_KIND_ICONS.fetch(question.kind.to_s), **options)
  end

  private

  # One query per request for all uploaded icons, however many icons the page draws.
  def site_icon_versions
    @_site_icon_versions ||= SiteIcon.versions
  end
end
