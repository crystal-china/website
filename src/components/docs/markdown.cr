class Docs::Markdown < BaseComponent
  needs source : String
  needs cache_key : String
  needs formatter : Tartrazine::Formatter

  def render : Nil
    div class: "prose" do
      raw render_markdown(source: source)
    end
  end

  private def render_markdown(*, source : String) : String
    MARKDOWN_CACHE.fetch(cache_key) do
      MarkdownHelpers.render(source: source, formatter: formatter)
    end
  end
end
