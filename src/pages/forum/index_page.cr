class Forum::IndexPage < ForumLayout
  needs topic_list_items : Array(TopicListItem)
  needs pages : Lucky::Paginator
  needs pinned_topic_links : Array(TopicLink) = [] of TopicLink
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
      topic_list_items: topic_list_items,
      pinned_topic_links: pinned_topic_links,
      pages: pages,
      filters: filters,
      unread_topic_ids: unread_topic_ids
    )
  end

  private def current_node : Node?
    node
  end
end
