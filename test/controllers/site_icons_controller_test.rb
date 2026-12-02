require "test_helper"

class SiteIconsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @icon = SiteIcon.create!(name: "quiz", source: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0h24"/></svg>')
  end

  test "serves an uploaded icon as a sandboxed, cacheable SVG to anyone" do
    get site_icon_path("quiz", v: 1)

    assert_response :success
    assert_equal "image/svg+xml", response.media_type
    assert_equal @icon.svg, response.body
    assert_includes response.headers["Content-Security-Policy"], "default-src 'none'"
    assert_includes response.headers["Content-Security-Policy"], "sandbox"
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_match(/public/, response.headers["Cache-Control"])
    assert_match(/inline/, response.headers["Content-Disposition"])
  end

  test "signed-in users get the same cacheable response" do
    sign_in users(:student)

    get site_icon_path("quiz", v: 1)

    assert_response :success
    assert_match(/public/, response.headers["Cache-Control"])
  end

  test "an icon with no upload is not found" do
    get site_icon_path("lesson")

    assert_response :not_found
  end
end
