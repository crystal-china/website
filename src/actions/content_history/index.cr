class ContentHistory::Index < ContentHistoryAction
  include Lucky::Paginator::BackendHelpers

  param topic_id : Int64?
  param comment_id : Int64?

  get "/content_history" do
    return head 400 if topic_id.nil? == comment_id.nil?

    author_id = history_author_id(topic_id: topic_id, comment_id: comment_id)

    return head 403 unless can_view_history?(author_id: author_id)

    query = ContentRevisionQuery.new
    query = topic_id ? query.topic_id(topic_id.not_nil!) : query.comment_id(comment_id.not_nil!)

    pages, revisions = paginate(
      query.id.desc_order.preload_editor,
      per_page: App::SMALL_PER_PAGE
    )

    component(
      ContentHistory::List,
      revisions: revisions.results,
      pages: pages
    )
  end
end
