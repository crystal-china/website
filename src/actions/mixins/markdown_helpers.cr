module MarkdownHelpers
  FRONT_MATTER_RE  = /\A---[ \t]*\n(?<yaml>.*?)\n---[ \t]*\n?/m
  MARKDOWN_OPTIONS = Markd::Options.new(gfm: true, toc: true)

  def self.split_yml_header(*, source : String) : Tuple(String?, String)
    match = source.match(FRONT_MATTER_RE)

    return {nil, source} unless match

    {
      match["yaml"],
      source.byte_slice(match[0].bytesize, source.bytesize - match[0].bytesize),
    }
  end

  def self.parse_yml_header(*, header : String?) : NamedTuple(title: String?, sub_title: String?)
    return {title: nil, sub_title: nil} unless header

    front_matter = YAML.parse(header)

    return {title: nil, sub_title: nil} if front_matter.raw.nil?

    {
      title:     front_matter["title"]?.try(&.as_s?),
      sub_title: front_matter["sub_title"]?.try(&.as_s?) || front_matter["subtitle"]?.try(&.as_s?),
    }
  end

  def self.render(*, source : String, formatter : Tartrazine::Formatter) : String
    unless source.includes?("```") || source.includes?("~~~")
      return Markd.to_html(
        source,
        options: MARKDOWN_OPTIONS,
        formatter: formatter
      )
    end

    document = Markd::Parser.parse(source, MARKDOWN_OPTIONS)
    walker = document.walker

    while (event = walker.next)
      node, entering = event

      next unless entering && MarkdownInfoBox.info_node?(node: node)

      MarkdownInfoBox.convert(
        node,
        MARKDOWN_OPTIONS,
        formatter
      )
    end

    Markd::HTMLRenderer.new(MARKDOWN_OPTIONS).render(document, formatter)
  end
end
