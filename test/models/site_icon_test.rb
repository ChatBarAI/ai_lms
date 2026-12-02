require "test_helper"

class SiteIconTest < ActiveSupport::TestCase
  SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><script>alert(1)</script><path d="M0 0h24"/></svg>'.freeze

  test "stores only the cleaned markup" do
    icon = SiteIcon.create!(name: "quiz", source: SVG)

    assert_equal '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0h24"/></svg>', icon.reload.svg
  end

  test "a file that cannot be cleaned is a plain error message" do
    icon = SiteIcon.new(name: "quiz", source: "<svg xmlns=\"http://www.w3.org/2000/svg\"><text>x</text></svg>")

    assert_not icon.valid?
    assert_equal [ "The file has no shapes that can be used as an icon." ], icon.errors.full_messages
  end

  test "only known icon names, once each" do
    assert_not SiteIcon.new(name: "nope", source: SVG).valid?

    SiteIcon.create!(name: "quiz", source: SVG)
    assert_not SiteIcon.new(name: "quiz", source: SVG).valid?
  end

  test "every name has a default file" do
    SiteIcon::NAMES.each do |name|
      assert Rails.root.join("app/assets/images/icons/default/#{name}.svg").exist?, "missing default for #{name}"
    end
  end
end
