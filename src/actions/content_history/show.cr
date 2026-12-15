class ContentHistory::Show < ContentHistoryAction
  include MarkdownFormatter

  param show_diff : Bool = false

  get "/content_history/:id" do
    revision = ContentRevisionQuery.new.id(id).preload_editor.first
    author_id = history_author_id(topic_id: revision.topic_id, comment_id: revision.comment_id)

    return head 403 unless can_view_history?(author_id: author_id)

    query = ContentRevisionQuery.new.id.lt(revision.id)
    query = if (topic_id = revision.topic_id)
              query.topic_id(topic_id)
            else
              query.comment_id(revision.comment_id.not_nil!)
            end
    previous_version_content = query.id.desc_order.first?.try(&.content)

    component(
      ContentHistory::Preview,
      revision: revision,
      formatter: formatter,
      show_diff: show_diff,
      previous_version_content: previous_version_content
    )
  end
end
