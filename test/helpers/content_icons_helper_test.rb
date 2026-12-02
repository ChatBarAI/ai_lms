require "test_helper"

class ContentIconsHelperTest < ActionView::TestCase
  tests ContentIconsHelper

  ICON_DIR = Rails.root.join("app/assets/images/icons/default")

  test "every content icon has a default SVG file and no file is unlisted" do
    files = Dir[ICON_DIR.join("*.svg")].map { |f| File.basename(f, ".svg") }
    assert_equal ContentIconsHelper::CONTENT_ICONS.sort, files.sort
  end

  test "every lesson material kind maps to a known icon" do
    assert_equal LessonMaterial.kinds.keys.sort, ContentIconsHelper::LESSON_MATERIAL_ICONS.keys.sort
    assert (ContentIconsHelper::LESSON_MATERIAL_ICONS.values - ContentIconsHelper::CONTENT_ICONS).empty?
  end

  test "every question kind maps to a known icon" do
    assert_equal Question.kinds.keys.sort, ContentIconsHelper::QUESTION_KIND_ICONS.keys.sort
    assert (ContentIconsHelper::QUESTION_KIND_ICONS.values - ContentIconsHelper::CONTENT_ICONS).empty?
  end

  test "content_icon renders a decorative masked span by default" do
    html = content_icon(:quiz)
    assert_includes html, 'class="cb-icon h-5 w-5"'
    assert_includes html, 'aria-hidden="true"'
    # ActionView::TestCase has no Sprockets context, so the path is not fingerprinted here.
    assert_match %r{--cb-icon: url\(/[a-z]+/icons/default/quiz(-\h+)?\.svg\)}, html
  end

  test "content_icon with a label is announced as an image" do
    html = content_icon("lesson", label: "Lesson", size_class: "h-4 w-4", class_name: "text-gray-500")
    assert_includes html, 'role="img"'
    assert_includes html, 'aria-label="Lesson"'
    assert_includes html, 'class="cb-icon h-4 w-4 text-gray-500"'
  end

  test "an uploaded icon replaces the default, with a URL that changes when it is replaced" do
    icon = SiteIcon.create!(name: "quiz", source: '<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0h24"/></svg>')

    assert_equal "/site_icons/quiz?v=#{(icon.updated_at.to_f * 1000).to_i}", content_icon_url(:quiz)
    assert_match %r{/icons/default/lesson}, content_icon_url(:lesson)
  end

  test "content_icon rejects unknown names" do
    assert_raises(ArgumentError) { content_icon(:nope) }
  end
end
