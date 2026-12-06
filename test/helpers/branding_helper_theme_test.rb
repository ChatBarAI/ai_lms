require "test_helper"

class BrandingHelperThemeTest < ActionView::TestCase
  include BrandingHelper

  test "first section accent defaults to amber for both modes" do
    css = theme_style_tag

    assert_equal 2, css.scan("--lead-accent:#f59e0b;").size
  end

  test "first section accent uses the Theme colours" do
    SiteSetting.current.update!(lead_accent_light: "#0ea5e9", lead_accent_dark: "#22c55e")

    css = theme_style_tag

    assert_match(/html\.theme-light,html\.theme-system\{[^}]*--lead-accent:#0ea5e9;/, css)
    assert_match(/html\.theme-dark\{[^}]*--lead-accent:#22c55e;/, css)
  end
end
