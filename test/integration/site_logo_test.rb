require "test_helper"

# Issue #196: one logo for light backgrounds, an optional one for dark backgrounds.
class SiteLogoTest < ActionDispatch::IntegrationTest
  setup do
    @setting = SiteSetting.current
    attach_logo(:logo, "logo-light.png")
  end

  test "without a dark logo every header keeps the single main logo and invert option" do
    @setting.update!(invert_logo_on_dark: true)

    get root_path
    assert_select "nav.site-nav img", count: 1
    assert_select "nav.site-nav img[src*=?][class=?]", "logo-light", "h-8 w-auto dark:invert"

    sign_in users(:admin)
    get admin_root_path
    assert_select "#admin-sidebar img[src*=?][class=?]", "logo-light", "h-8 w-auto dark:invert"
    assert_select "header img[src*=?][class=?]", "logo-light", "h-8 w-auto dark:invert"
  end

  test "admin bar uses the dark logo in the sidebar and mobile bar" do
    attach_logo(:logo_dark, "logo-dark.png")
    sign_in users(:admin)

    get admin_root_path

    assert_select "#admin-sidebar img", count: 1
    assert_select "#admin-sidebar img[src*=?][class=?]", "logo-dark", "h-8 w-auto"
    assert_select "header img", count: 1
    assert_select "header img[src*=?][class=?]", "logo-dark", "h-8 w-auto"
  end

  test "learner header swaps to the dark logo in dark mode and ignores invert" do
    attach_logo(:logo_dark, "logo-dark.png")
    @setting.update!(invert_logo_on_dark: true)

    get root_path

    assert_select "nav.site-nav img", count: 2
    assert_select "nav.site-nav img[src*=?][class=?]", "logo-light", "h-8 w-auto dark:hidden"
    assert_select "nav.site-nav img[src*=?][class=?]", "logo-dark", "h-8 w-auto hidden dark:inline"
    assert_no_match "dark:invert", response.body
  end

  test "class override keeps its size on both swapped logos" do
    attach_logo(:logo_dark, "logo-dark.png")
    purchase = Purchase.create!(user: users(:student), course: courses(:algebra), account_id: "acct_test", livemode: false,
      course_title: "Algebra", amount_minor: 1000, currency: "eur", tax_mode: "exempt", tax_behavior: "exclusive",
      return_base_url: "https://lms.example", attempt_key: "logo-test", eligibility: { eligible: true })
    sign_in users(:student)

    get purchase_path(purchase)

    assert_response :success
    assert_select "img[src*=?][class=?]", "logo-light", "h-10 w-auto dark:hidden"
    assert_select "img[src*=?][class=?]", "logo-dark", "h-10 w-auto hidden dark:inline"
  end

  private

  def attach_logo(name, filename)
    @setting.public_send(name).attach(io: File.open(file_fixture("poster.png")), filename: filename, content_type: "image/png")
  end
end
