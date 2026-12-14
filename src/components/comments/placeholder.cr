class Comments::Placeholder < BaseComponent
  needs comment_section_id : Int64
  needs focused_comment_id : Int64? = nil

  def render : Nil
    focus_id = context.request.query_params["comment_id"]?.try(&.to_i64?) || focused_comment_id
    trigger = focus_id ? "load" : (context.request.headers["Referer"]? ? "revealed" : "load")
    path = Htmx::Comments::Index.with(comment_section_id: comment_section_id, comment_id: focus_id).path

    div(
      role: "feed",
      id: "comments",
      hx_get: path,
      hx_trigger: trigger,
      hx_swap: "outerHTML"
    ) do
      mount Shared::Spinner, text: r("common.loading_comments").t
    end
  end
end
