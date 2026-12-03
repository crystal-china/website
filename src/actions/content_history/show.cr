class ContentHistory::Show < ContentHistoryAction
  include MarkdownFormatter

  get "/content_history/:id" do
    revision = ContentRevisionQuery.new.id(id).preload_editor.first
    author_id = history_author_id(topic_id: revision.topic_id, comment_id: revision.comment_id)

    return head 403 unless can_view_history?(author_id: author_id)

    component(
      ContentHistory::Preview,
      revision: revision,
      formatter: formatter
    )
  end
end
