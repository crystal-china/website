class Forum::IndexPage < ForumLayout
  needs topics : TopicQuery
  needs pages : Lucky::Paginator
  needs pinned_topics : Array(Topic) = [] of Topic
  needs node : Node? = nil
  needs unread_topic_ids : Set(Int64) = Set(Int64).new

  def page_title : String
    Forum::ListHeader.page_title(node)
  end

  def forum_content : Nil
    mount(
      Forum::ListHeader,
      node: node,
      filters: filters
    )

    mount(
      Forum::List,
      topics: topics,
      pinned_topics: pinned_topics,
      pages: pages,
      filters: filters,
      unread_topic_ids: unread_topic_ids
    )
  end

  private def current_node : Node?
    node
  end
end
