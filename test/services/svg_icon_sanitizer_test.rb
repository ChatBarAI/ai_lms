require "test_helper"

class SvgIconSanitizerTest < ActiveSupport::TestCase
  LUCIDE_QUIZ = <<~SVG.freeze
    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"/><path d="M12 17h.01"/></svg>
  SVG

  def clean(svg) = SvgIconSanitizer.call(svg)

  def assert_rejected(svg, message = nil)
    error = assert_raises(SvgIconSanitizer::Invalid) { clean(svg) }
    assert_match message, error.message if message
  end

  # --- Files that should be accepted --------------------------------------------------

  test "keeps a normal outline icon, its shapes and drawing attributes" do
    result = clean(LUCIDE_QUIZ)

    assert result.start_with?('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"')
    assert_includes result, 'stroke="currentColor"'
    assert_includes result, 'stroke-linecap="round"'
    assert_includes result, '<circle cx="12" cy="12" r="10"/>'
    assert_includes result, '<path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"/>'
  end

  test "accepts design-tool exports with an XML declaration, plain DOCTYPE, comments and metadata" do
    svg = <<~SVG
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
      <!-- Generator: Some Design Tool -->
      <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" version="1.1" viewBox="0 0 48 48">
        <title>Quiz</title><desc>An icon</desc><metadata>stuff</metadata>
        <g fill="#000" transform="translate(2 2)"><rect x="4" y="4" width="40" height="40" rx="4"/></g>
      </svg>
    SVG

    result = clean(svg)

    assert_includes result, 'viewBox="0 0 48 48"'
    assert_includes result, '<g fill="#000" transform="translate(2 2)"><rect x="4" y="4" width="40" height="40" rx="4"/></g>'
    assert_no_match(/title|desc|metadata|xlink|version|Generator/, result)
  end

  test "builds a viewBox from width and height, or falls back to 24 by 24" do
    assert_includes clean('<svg xmlns="http://www.w3.org/2000/svg" width="32px" height="32px"><path d="M0 0h32v32z"/></svg>'), 'viewBox="0 0 32 32"'
    assert_includes clean('<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0h24v24z"/></svg>'), 'viewBox="0 0 24 24"'
  end

  # --- Hostile files: dangerous parts are removed -------------------------------------

  test "removes script elements" do
    result = clean('<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script><path d="M0 0h24"/></svg>')

    assert_no_match(/script|alert/i, result)
    assert_includes result, '<path d="M0 0h24"/>'
  end

  test "removes event handler attributes everywhere" do
    result = clean('<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"><g onclick="alert(2)"><path onmouseover="alert(3)" d="M0 0h24"/></g></svg>')

    assert_no_match(/on\w+=|alert/i, result)
  end

  test "removes links, javascript urls, images, use and foreignObject" do
    svg = <<~SVG
      <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
        <a href="javascript:alert(1)"><path d="M1 1h2"/></a>
        <a xlink:href="javascript:alert(1)"><path d="M1 1h2"/></a>
        <image href="https://evil.example/x.png" width="24" height="24"/>
        <use href="https://evil.example/sprite.svg#icon"/>
        <foreignObject width="24" height="24"><body xmlns="http://www.w3.org/1999/xhtml"><script>alert(1)</script></body></foreignObject>
        <iframe src="https://evil.example"/>
        <path d="M0 0h24"/>
      </svg>
    SVG

    result = clean(svg)

    assert_no_match(/href|javascript|image|use|foreignObject|iframe|evil|script/i, result)
    assert_includes result, '<path d="M0 0h24"/>'
  end

  test "removes style elements and style and class attributes" do
    result = clean('<svg xmlns="http://www.w3.org/2000/svg"><style>path{fill:url(https://evil.example)}</style><path class="x" style="fill:url(#a)" d="M0 0h24"/></svg>')

    assert_no_match(/style|class|url/i, result)
  end

  test "drops attribute values that could reference other files or run code" do
    svg = <<~SVG
      <svg xmlns="http://www.w3.org/2000/svg">
        <path fill="url(https://evil.example/#p)" d="M0 0h24"/>
        <path stroke="javascript:alert(1)" d="M0 0h24"/>
        <path fill="&quot; onload=&quot;alert(1)" d="M0 0h24"/>
        <path transform="expression(alert(1))" d="M0 0h24"/>
      </svg>
    SVG

    result = clean(svg)

    assert_no_match(/url|javascript|onload|expression|alert/i, result)
    assert_equal 4, result.scan("<path").size
  end

  test "drops animation elements that could change attributes later" do
    result = clean('<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0h24"><set attributeName="onload" to="alert(1)"/></path><animate attributeName="href" values="javascript:alert(1)"/></svg>')

    assert_no_match(/set|animate|alert/i, result)
  end

  test "drops elements from other namespaces" do
    result = clean('<svg xmlns="http://www.w3.org/2000/svg" xmlns:h="http://www.w3.org/1999/xhtml"><h:script>alert(1)</h:script><path d="M0 0h24"/></svg>')

    assert_no_match(/script|alert/i, result)
  end

  # --- Files that are refused outright ------------------------------------------------

  test "refuses entity definitions (billion laughs, external entities)" do
    assert_rejected <<~SVG, /entities/
      <?xml version="1.0"?>
      <!DOCTYPE svg [<!ENTITY lol "lol"><!ENTITY lol2 "&lol;&lol;&lol;">]>
      <svg xmlns="http://www.w3.org/2000/svg"><path d="&lol2;"/></svg>
    SVG
    assert_rejected <<~SVG, /entities/
      <!DOCTYPE svg [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
      <svg xmlns="http://www.w3.org/2000/svg"><path d="&xxe;"/></svg>
    SVG
  end

  test "refuses files that are empty, not XML, not SVG or have no shapes" do
    assert_rejected "", /empty/
    assert_rejected "not an svg at all", /not valid SVG/
    assert_rejected '<html><body><svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0"/></svg></body></html>', /not an SVG/
    assert_rejected '<svg xmlns="http://www.w3.org/1999/xhtml"><path d="M0 0"/></svg>', /not an SVG/
    assert_rejected '<svg xmlns="http://www.w3.org/2000/svg"><text>Hi</text><script>alert(1)</script></svg>', /no shapes/
  end

  test "refuses oversized files and files with too many elements" do
    assert_rejected "<svg xmlns=\"http://www.w3.org/2000/svg\">#{'<path d="M0 0h1"/>' * 3_000}</svg>", /larger than 50 KB/
    assert_rejected "<svg xmlns=\"http://www.w3.org/2000/svg\">#{'<g/>' * 10}#{'<path/>' * 501}</svg>", /too many elements/
  end

  test "the output always parses and contains nothing outside the allowlist" do
    result = clean(LUCIDE_QUIZ)
    document = Nokogiri::XML(result) { |config| config.strict }
    names = document.root.xpath("descendant-or-self::*").map(&:name).uniq

    assert_equal %w[circle path svg], names.sort
  end
end
