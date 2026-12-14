require "../spec_helper"

describe Comments::Placeholder do
  it "preserves lazy navigation and immediately loads focused comments with URL precedence" do
    [
      {referer: false, query: nil, focus: nil, expected_focus: nil, trigger: "load"},
      {referer: true, query: nil, focus: nil, expected_focus: nil, trigger: "revealed"},
      {referer: true, query: nil, focus: 7_i64, expected_focus: 7_i64, trigger: "load"},
      {referer: true, query: "9", focus: 7_i64, expected_focus: 9_i64, trigger: "load"},
      {referer: true, query: "invalid", focus: 7_i64, expected_focus: 7_i64, trigger: "load"},
      {referer: true, query: "invalid", focus: nil, expected_focus: nil, trigger: "revealed"},
    ].each do |scenario|
      context = time_zone_context
      context.request.headers["Referer"] = "https://example.com/forum" if scenario[:referer]

      if (comment_id = scenario[:query])
        context.request.query_params["comment_id"] = comment_id
      end

      html = Comments::Placeholder.new(
        comment_section_id: 42_i64,
        focused_comment_id: scenario[:focus],
        current_user: nil
      ).context(context).render_to_string
      placeholder = XML.parse_html(html).xpath_node("//div[@id='comments']").not_nil!

      placeholder["role"].should eq("feed")
      placeholder["hx-trigger"].should eq(scenario[:trigger])
      placeholder["hx-swap"].should eq("outerHTML")
      placeholder["hx-get"].should eq(Htmx::Comments::Index.with(
        comment_section_id: 42_i64,
        comment_id: scenario[:expected_focus]
      ).path)
    end
  end
end
