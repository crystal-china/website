module HourlySchedule
  MARKER      = /TableScheduler20250703 year: (\d+), month: (\d+)/
  PLACEHOLDER = %(<div data-table-scheduler></div>)
end

class Docs::Markdown
  private def render_markdown(*, source : String) : String
    match = source.match(HourlySchedule::MARKER)

    return previous_def unless match

    content = source.sub(HourlySchedule::MARKER) { HourlySchedule::PLACEHOLDER }
    html = previous_def(source: content)

    # Keep viewer-specific controls and current availability outside the HTML cache.
    html.sub(HourlySchedule::PLACEHOLDER) do
      TableScheduler.new(
        year: match[1].to_i,
        month: match[2].to_i,
        current_user: current_user
      ).render_to_string
    end
  end
end
