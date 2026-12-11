@[Rosetta::Translatable::Config(prefix: "forum.index_page")]
class Forum::List < BaseComponent
  needs topics : TopicQuery
  needs pages : Lucky::Paginator
  needs pinned_topics : Array(Topic) = [] of Topic
  needs node : Node? = nil
  needs followed_topics : Bool = false
  needs only_show_unread : Bool = false
  needs order_by : String = "desc"
  needs only_show_unanswered : Bool = false
  needs unread_topic_ids : Set(Int64) = Set(Int64).new

  def render : Nil
    render_pinned_topics

    current_topics = topics.results

    section id: "forum-topics" do
      if current_topics.empty?
        para(
          empty_message,
          class: "app-panel m-0 px-6 py-10 text-center text-gray-500"
        )
      else
        div class: "app-panel divide-y divide-gray-200 overflow-hidden" do
          current_topics.each do |topic|
            render_topic_item(topic)
          end
        end
      end

      # 分页、节点和主题链接替换社区区域；作者链接仍走整页导航。
      div(
        "hx-target:inherited": "#forum-content",
        "hx-swap:inherited": "outerHTML show:top showTarget:body",
        "hx-sync:inherited": "#forum-content:replace"
      ) do
        mount Shared::Pagination, pages: pages
      end
    end
  end

  private def render_pinned_topics : Nil
    return if pinned_topics.empty?

    section id: "forum-pinned-topics", class: "app-panel mb-5 px-6 py-3" do
      h2 r("common.pinned").t, class: "m-0 mb-1 text-xs font-medium text-gray-500"

      ul class: "m-0 list-none divide-y divide-gray-100 p-0" do
        pinned_topics.each do |topic|
          render_pinned_topic(topic: topic)
        end
      end
    end
  end

  private def render_pinned_topic(*, topic : Topic) : Nil
    li class: "flex items-start gap-3 py-1" do
      link(
        title: topic.title,
        to: Forum::Show.with(
          id: topic.id,
          node: node.try(&.slug),
          following: followed_topics?,
          only_show_unread: only_show_unread?,
          order_by: order_by,
          only_show_unanswered: only_show_unanswered?
        ),
        hx_target: "#forum-content",
        hx_swap: "outerHTML show:top showTarget:body",
        hx_sync: "#forum-content:replace",
        class: "group relative min-w-0 flex-1 text-sm leading-6 font-medium text-[#145591] no-underline"
      ) do
        if unread_topic_ids.includes?(topic.id)
          span title: r(".unread").t, class: "absolute -left-4 top-2 h-2 w-2 rounded-full bg-sky-600"
        end

        span topic.title, class: "block truncate group-hover:underline"
      end

      span "##{topic.id}", class: "shrink-0 text-xs leading-6 text-gray-400"
    end
  end

  private def render_topic_item(topic : Topic) : Nil
    article class: "flex flex-col gap-3 px-6 py-5 transition-colors hover:bg-gray-50 sm:flex-row sm:items-center" do
      div class: "min-w-0 flex-1" do
        h2 class: "relative m-0 text-lg font-semibold" do
          if unread_topic_ids.includes?(topic.id)
            span(
              title: r(".unread").t,
              class: "absolute -left-4 top-2 h-2.5 w-2.5 rounded-full bg-sky-600"
            )
          end

          link(
            topic.title,
            to: Forum::Show.with(
              id: topic.id,
              node: node.try(&.slug),
              following: followed_topics?,
              only_show_unread: only_show_unread?,
              order_by: order_by,
              only_show_unanswered: only_show_unanswered?
            ),
            hx_target: "#forum-content",
            hx_swap: "outerHTML show:top showTarget:body",
            hx_sync: "#forum-content:replace",
            class: "text-[#145591] no-underline hover:underline"
          )

          span "##{topic.id}", class: "ml-2 inline-block text-sm font-normal text-gray-500"

          if topic.pinned?
            span r("common.pinned").t, class: "ml-2 inline-flex rounded-md bg-amber-50 px-2 py-0.5 align-middle text-xs font-medium text-amber-800"
          end

          if topic.closed?
            span r("common.closed").t, class: "ml-2 inline-flex rounded-md bg-gray-100 px-2 py-0.5 align-middle text-xs font-medium text-gray-600"
          end
        end

        para class: "mt-2 mb-0 flex flex-wrap items-center gap-x-1 text-xs text-gray-500" do
          link(
            topic.node.name,
            to: Forum::Index.with(
              node: topic.node.slug,
              following: followed_topics?,
              only_show_unread: only_show_unread?,
              order_by: order_by,
              only_show_unanswered: only_show_unanswered?
            ),
            title: topic.node.name,
            "aria-label": r(".node_label").t(name: topic.node.name),
            hx_target: "#forum-content",
            hx_swap: "outerHTML show:top showTarget:body",
            hx_sync: "#forum-content:replace",
            class: "mr-1 inline-flex items-center rounded border-x-2 bg-gray-100 px-2 py-0.5 font-medium text-gray-600 no-underline hover:bg-gray-200",
            # 颜色使用 style 来设定，可以动态修改.
            style: "border-color: #{topic.node.color}"
          )
          mount(
            Shared::UserName,
            user: topic.user,
            show_login_name: false
          )
          local_time(
            topic.created_at,
            r(".posted_at").t(time: relative_time(topic.created_at))
          )

          if topic.last_reply_user
            span class: "metadata-separator"
            mount Forum::LastReply, topic: topic
          end

          if (edited_at = topic.edited_at)
            span class: "metadata-separator"
            local_time(
              edited_at,
              r(".edited_at").t(time: relative_time(edited_at))
            )
          end
        end
      end

      div class: "flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-gray-500 sm:shrink-0 sm:flex-col sm:items-end" do
        span r(".reply_count").t(count: topic.replies_count), class: "font-medium text-gray-700"
        span r("common.view_count").t(count: topic.view_count)
      end
    end
  end

  private def empty_message : String
    if only_show_unread?
      r(".no_unread_topics").t
    elsif only_show_unanswered?
      r(".no_unanswered_topics").t
    elsif followed_topics?
      r(".no_followed_topics").t
    else
      r("common.no_topics").t
    end
  end
end
