# Rebuilds an uploaded SVG icon from an allowlist, so only plain shapes survive.
#
# Icons are shown as CSS masks (see ContentIconsHelper), which never run script, but the
# stored file is also reachable at its own URL. Nothing from the upload is copied through
# as-is: a new document is written containing only allowlisted shape elements and drawing
# attributes whose values look like geometry or colours. Script, event handlers, styles,
# links, embedded images, foreignObject, entities and anything outside the SVG namespace
# are dropped or rejected.
#
#   SvgIconSanitizer.call(raw_svg) # => clean SVG string, or raises SvgIconSanitizer::Invalid
class SvgIconSanitizer
  class Invalid < StandardError; end

  MAX_BYTES = 50.kilobytes
  MAX_ELEMENTS = 500
  SVG_NAMESPACE = "http://www.w3.org/2000/svg".freeze

  SHAPE_ELEMENTS = %w[g path circle ellipse rect line polyline polygon].freeze

  PRESENTATION_ATTRIBUTES = %w[
    fill fill-rule fill-opacity clip-rule opacity transform
    stroke stroke-width stroke-linecap stroke-linejoin stroke-miterlimit stroke-opacity
  ].freeze

  GEOMETRY_ATTRIBUTES = %w[d cx cy r rx ry x y x1 y1 x2 y2 width height points].freeze

  ELEMENT_ATTRIBUTES = (PRESENTATION_ATTRIBUTES + GEOMETRY_ATTRIBUTES).freeze

  # Geometry, numbers, colours (#hex, names, currentColor) and transform functions.
  # No "url(", quotes, angle brackets, semicolons, colons or backslashes can get through.
  SAFE_VALUE = /\A[a-zA-Z0-9\s.,\-+#%()]*\z/
  FORBIDDEN_VALUE = /url|expression|javascript|data/i

  NUMBER = /-?\d+(?:\.\d+)?/

  def self.call(raw)
    new(raw).call
  end

  def initialize(raw)
    @raw = raw.to_s
  end

  def call
    raise Invalid, "The file is empty." if @raw.strip.empty?
    raise Invalid, "The file is larger than #{MAX_BYTES / 1.kilobyte} KB." if @raw.bytesize > MAX_BYTES
    # A plain DOCTYPE (common in design-tool exports) is harmless; entity definitions are not.
    raise Invalid, "The file must not define entities." if @raw.match?(/<!ENTITY|<!DOCTYPE[^>]*\[/i)

    root = parse_root
    @element_count = 0
    shapes = root.element_children.filter_map { |child| clean_element(child) }
    raise Invalid, "The file has no shapes that can be used as an icon." if shapes.empty?

    attributes = { "xmlns" => SVG_NAMESPACE, "viewBox" => view_box(root) }
    attributes.merge!(safe_attributes(root, PRESENTATION_ATTRIBUTES))
    "<svg #{attribute_string(attributes)}>#{shapes.join}</svg>"
  end

  private

  def parse_root
    document = Nokogiri::XML(@raw) { |config| config.strict.nonet }
    root = document.root
    raise Invalid, "The file is not an SVG image." unless root && root.name == "svg" && svg_namespace?(root)

    root
  rescue Nokogiri::XML::SyntaxError
    raise Invalid, "The file is not valid SVG."
  end

  def svg_namespace?(node)
    node.namespace.nil? || node.namespace.href == SVG_NAMESPACE
  end

  # Returns the cleaned markup for an allowlisted element, or nil to drop it (and its children).
  def clean_element(node)
    return nil unless SHAPE_ELEMENTS.include?(node.name) && svg_namespace?(node)

    @element_count += 1
    raise Invalid, "The file has too many elements (over #{MAX_ELEMENTS})." if @element_count > MAX_ELEMENTS

    attributes = safe_attributes(node, ELEMENT_ATTRIBUTES)
    if node.name == "g"
      children = node.element_children.filter_map { |child| clean_element(child) }
      return nil if children.empty?

      "<g#{attribute_string(attributes, leading_space: true)}>#{children.join}</g>"
    else
      "<#{node.name}#{attribute_string(attributes, leading_space: true)}/>"
    end
  end

  def safe_attributes(node, allowed)
    node.attribute_nodes.each_with_object({}) do |attribute, safe|
      next unless attribute.namespace.nil? && allowed.include?(attribute.name)

      value = attribute.value.strip
      next unless value.match?(SAFE_VALUE) && !value.match?(FORBIDDEN_VALUE)

      safe[attribute.name] = value
    end
  end

  # Keeps a valid viewBox; otherwise builds one from width/height, or assumes 24x24.
  def view_box(root)
    numbers = root["viewBox"].to_s.scan(NUMBER)
    return numbers.join(" ") if numbers.size == 4 && numbers[2].to_f.positive? && numbers[3].to_f.positive?

    width = root["width"].to_s[/\A#{NUMBER}/]
    height = root["height"].to_s[/\A#{NUMBER}/]
    return "0 0 #{width} #{height}" if width.to_f.positive? && height.to_f.positive?

    "0 0 24 24"
  end

  def attribute_string(attributes, leading_space: false)
    return "" if attributes.empty?

    text = attributes.map { |name, value| %(#{name}="#{ERB::Util.html_escape(value)}") }.join(" ")
    leading_space ? " #{text}" : text
  end
end
