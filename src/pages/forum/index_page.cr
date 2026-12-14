class Forum::IndexPage < ForumLayout
  needs nodes : Array(Node)
  needs filters : Forum::Filters = Forum::Filters.new
  needs unread_node_ids : Set(Int64) = Set(Int64).new
  needs latest_topic_links : Array(TopicLink) = [] of TopicLink
  needs topic_list_items : Array(TopicListItem)
  needs pages : Lucky::Paginator
  needs pinned_topic_links : Array(TopicLink) = [] of TopicLink
  needs node : Node? = nil
  needs unread_topic_ids : Set(Int64) = Set(Int64).new

  def page_title : String
    Forum::ListHeader.page_title(node)
  end

  def forum_content : Nil
    div class: "flex flex-col items-start gap-6 lg:flex-row" do
      mount(
        Forum::NodeNavigation,
        nodes: nodes,
        node: node,
        filters: filters,
        unread_node_ids: unread_node_ids
      )

      # 列表和详情共用文档的阅读宽度，切换时保持内容区域的位置和宽度。
      div class: "relative w-full min-w-0 max-w-[90ch] flex-1" do
        render_topic_list

        mount Forum::RightSidebar do
          mount(
            Forum::LatestTopics,
            topic_links: latest_topic_links,
            node: node,
            filters: filters
          )
        end
      end
    end
  end

  private def render_topic_list : Nil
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
end
