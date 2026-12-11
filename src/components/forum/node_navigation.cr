class Forum::NodeNavigation < BaseComponent
  needs nodes : Array(Node)
  needs node : Node? = nil
  needs followed_topics : Bool = false
  needs only_show_unread : Bool = false
  needs order_by : String = "desc"
  needs only_show_unanswered : Bool = false
  needs unread_node_ids : Set(Int64) = Set(Int64).new

  def render : Nil
    aside class: "w-full min-w-0 shrink-0 lg:w-56" do
      nav(
        class: "desktop-sidebar app-panel p-3 lg:w-56",
        "aria-label": r("forum_layout.nodes").t,
        "hx-target:inherited": "#forum-content",
        "hx-swap:inherited": "outerHTML show:top showTarget:body",
        "hx-sync:inherited": "#forum-content:replace"
      ) do
        render_node_list
      end
    end
  end

  private def render_node_list : Nil
    ul class: "m-0 flex list-none gap-1 overflow-x-auto p-0 lg:flex-col lg:overflow-visible" do
      render_all_topics_link

      nodes.each do |listed_node|
        render_node_link(listed_node: listed_node)
      end
    end
  end

  private def render_all_topics_link : Nil
    li class: "shrink-0" do
      link(
        to: Forum::Index.with(
          following: followed_topics?,
          only_show_unread: only_show_unread?,
          order_by: order_by,
          only_show_unanswered: only_show_unanswered?
        ),
        class: node_link_classes(active: node.nil?)
      ) do
        span r("forum_layout.all_topics").t
      end
    end
  end

  private def render_node_link(*, listed_node : Node) : Nil
    li class: "shrink-0" do
      link(
        to: Forum::Index.with(
          node: listed_node.slug,
          following: followed_topics?,
          only_show_unread: only_show_unread?,
          order_by: order_by,
          only_show_unanswered: only_show_unanswered?
        ),
        class: node_link_classes(active: node.try(&.id) == listed_node.id)
      ) do
        span class: "inline-flex items-center gap-2" do
          span class: "h-2.5 w-2.5 shrink-0 rounded-full", style: "background-color: #{listed_node.color}"
          text listed_node.name
        end

        render_unread_indicator(node_id: listed_node.id)
      end
    end
  end

  private def node_link_classes(*, active : Bool) : String
    # 实测，方法调用两次，打印这个字符串的 object_id，结果完全相同，说明是同一个对象。
    # 但是拼接结果总是新对象，因为存在字符串插值。
    link_classes = "flex items-center gap-2 rounded-lg px-3 py-2 text-sm font-medium whitespace-nowrap no-underline transition-colors"
    active_classes = "bg-gray-900 text-white"
    inactive_classes = "text-gray-700 hover:bg-gray-100 hover:text-gray-950"

    "#{link_classes} #{active ? active_classes : inactive_classes}"
  end

  private def render_unread_indicator(*, node_id : Int64) : Nil
    return unless unread_node_ids.includes?(node_id)

    span(
      title: r("forum.index_page.only_unread").t,
      class: "ml-auto h-2.5 w-2.5 shrink-0 rounded-full bg-sky-600"
    )
  end
end
