require "test_helper"

class Admin::SiteIconsControllerTest < ActionDispatch::IntegrationTest
  SQUARE = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect x="2" y="2" width="20" height="20"/></svg>'.freeze

  def svg_file(name, body = SQUARE)
    Rack::Test::UploadedFile.new(StringIO.new(body), "image/svg+xml", original_filename: name)
  end

  def icons_tab = edit_admin_site_setting_path(section: "icons", anchor: "icons")

  setup { sign_in users(:admin) }

  test "the Icons tab lists every icon with its file name and source" do
    SiteIcon.create!(name: "quiz", source: SQUARE)

    get edit_admin_site_setting_path(section: "icons")

    assert_response :success
    assert_select "button[data-site-settings-tab-key=icons]", text: "Icons"
    assert_select "section#icons li[id^='icon-']", count: SiteIcon::NAMES.size
    assert_select "#icon-quiz", text: /Uploaded/
    assert_select "#icon-quiz .cb-icon[style*='/site_icons/quiz']"
    assert_select "#icon-lesson", text: /Default/
    assert_select "#icon-lesson", text: /lesson\.svg/
    assert_select "#icon-quiz form[action=?] button", admin_site_icon_path("quiz"), text: "Reset"
    assert_select "#icon-lesson form[action=?]", admin_site_icon_path("lesson"), count: 0
  end

  test "uploading one icon stores the cleaned file" do
    post admin_site_icons_path, params: { name: "quiz", files: [ svg_file("anything.svg", SQUARE.sub("<rect", "<script>alert(1)</script><rect")) ] }

    assert_redirected_to icons_tab
    assert_equal "Quiz icon updated.", flash[:notice]
    assert_no_match(/script/, SiteIcon.find_by!(name: "quiz").svg)
  end

  test "uploading again replaces the icon" do
    SiteIcon.create!(name: "quiz", source: SQUARE)

    post admin_site_icons_path, params: { name: "quiz", files: [ svg_file("x.svg", SQUARE.sub("rect", "circle cx=\"12\" cy=\"12\" r=\"9\"").sub(' x="2" y="2" width="20" height="20"', "")) ] }

    assert_equal 1, SiteIcon.where(name: "quiz").count
    assert_includes SiteIcon.find_by!(name: "quiz").svg, "<circle"
  end

  test "bulk upload matches file names to icons and reports the rest" do
    post admin_site_icons_path, params: { files: [
      svg_file("quiz.svg"), svg_file("AI-Tutor.SVG"), svg_file("banana.svg"), svg_file("lesson.svg", "not svg")
    ] }

    assert_redirected_to icons_tab
    assert_equal %w[ai_tutor quiz], SiteIcon.order(:name).pluck(:name)
    assert_equal "2 icons updated: Quiz and Ai tutor.", flash[:notice]
    assert_includes flash[:alert], "banana.svg: no icon is called “banana”."
    assert_includes flash[:alert], "lesson.svg: The file is not valid SVG."
  end

  test "a bad file leaves the existing icon in place" do
    SiteIcon.create!(name: "quiz", source: SQUARE)
    before = SiteIcon.find_by!(name: "quiz").svg

    post admin_site_icons_path, params: { name: "quiz", files: [ svg_file("quiz.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\"><text>x</text></svg>") ] }

    assert_equal before, SiteIcon.find_by!(name: "quiz").reload.svg
    assert_match(/no shapes/, flash[:alert])
  end

  test "an oversized file is refused without being read in full" do
    big = "<svg xmlns=\"http://www.w3.org/2000/svg\">#{'<path d="M0 0h1"/>' * 5_000}</svg>"

    post admin_site_icons_path, params: { name: "quiz", files: [ svg_file("quiz.svg", big) ] }

    assert_not SiteIcon.exists?(name: "quiz")
    assert_match(/larger than 50 KB/, flash[:alert])
  end

  test "submitting no files asks for one" do
    post admin_site_icons_path, params: { name: "quiz" }

    assert_redirected_to icons_tab
    assert_equal "Choose at least one SVG file to upload.", flash[:alert]
  end

  test "reset removes the upload so the default is used again" do
    SiteIcon.create!(name: "quiz", source: SQUARE)

    delete admin_site_icon_path("quiz")

    assert_redirected_to icons_tab
    assert_not SiteIcon.exists?(name: "quiz")
    assert_equal "Quiz icon reset to the default.", flash[:notice]
  end

  test "only admins can change icons" do
    sign_out users(:admin)
    sign_in users(:instructor)

    post admin_site_icons_path, params: { name: "quiz", files: [ svg_file("quiz.svg") ] }
    assert_redirected_to root_path
    assert_not SiteIcon.exists?(name: "quiz")

    SiteIcon.create!(name: "lesson", source: SQUARE)
    delete admin_site_icon_path("lesson")
    assert SiteIcon.exists?(name: "lesson")
  end
end
