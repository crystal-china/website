class ContentHistory::Diff < BaseComponent
  needs previous : String
  needs current : String

  MAX_DIFF_BYTES = 1_000_000

  def render : Nil
    if previous == current
      para r(".unchanged").t, class: "text-sm text-gray-500"

      return
    end

    # 限制左右总字节数不超过 100 万， 大约 977K，一兆。
    if previous.bytesize.to_i64 + current.bytesize > MAX_DIFF_BYTES
      para r(".too_large").t, class: "text-sm text-gray-500"

      return
    end

    Agate::Patch.from_strings(previous, current).each_hunk do |hunk|
      render_hunk(hunk: hunk)
    end
  end

  private def render_hunk(*, hunk : Agate::Diff::Hunk) : Nil
    div class: "mb-3 overflow-hidden rounded-lg border border-gray-200 bg-gray-50" do
      div "@@ -#{hunk.old_start},#{hunk.old_lines} +#{hunk.new_start},#{hunk.new_lines} @@", class: "bg-gray-100 px-4 py-2 font-mono text-xs text-gray-500"

      pre class: "m-0 p-4 font-mono text-sm leading-7 break-words whitespace-pre-wrap" do
        hunk.lines.each do |line|
          if line.addition?
            ins line.content, class: "block bg-emerald-100 text-emerald-900 no-underline"
          elsif line.deletion?
            del line.content, class: "block bg-red-100 text-red-900"
          elsif line.context?
            span line.content, class: "block"
          end
        end
      end
    end
  end
end
