class Docs::Markdown < BaseComponent
  TABLE_SCHEDULER_RE          = /TableScheduler20250703 year: (\d+), month: (\d+)/
  TABLE_SCHEDULER_PLACEHOLDER = %(<div data-table-scheduler></div>)

  needs source : String
  needs cache_key : String
  needs formatter : Tartrazine::Formatter

  def render : Nil
    content = source
    scheduler = content.match(TABLE_SCHEDULER_RE).try do |match|
      {match[1].to_i, match[2].to_i}
    end

    if scheduler
      content = content.sub(TABLE_SCHEDULER_RE) { TABLE_SCHEDULER_PLACEHOLDER }
    end

    html = MARKDOWN_CACHE.fetch(cache_key) do
      MarkdownHelpers.render(source: content, formatter: formatter)
    end

    if scheduler
      year, month = scheduler
      html = html.sub(TABLE_SCHEDULER_PLACEHOLDER) do
        TableScheduler.new(
          year: year,
          month: month,
          current_user: current_user
        ).render_to_string
      end
    end

    div class: "prose" do
      raw html
    end
  end
end
