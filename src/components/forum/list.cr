@[Rosetta::Translatable::Config(prefix: "forum.index_page")]
class Forum::List < BaseComponent
  needs topic_summaries : Array(TopicSummary)
  needs pages : Lucky::Paginator
  needs pinned_topic_links : Array(TopicLink) = [] of TopicLink
  needs filters : Forum::Filters
  needs unread_topic_ids : Set(Int64) = Set(Int64).new

  def render : Nil
    render_pinned_topic_links

    section id: "forum-topics" do
      if topic_summaries.empty?
        para(
          empty_message,
          class: "app-panel m-0 px-6 py-10 text-center text-gray-500"
        )
      else
        div class: "app-panel divide-y divide-gray-200 overflow-hidden" do
          topic_summaries.each do |topic_summary|
            render_topic_summary(topic_summary: topic_summary)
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

  private def render_pinned_topic_links : Nil
    return if pinned_topic_links.empty?

    section id: "forum-pinned-topics", class: "app-panel mb-5 px-6 py-3" do
      h2 r("common.pinned").t, class: "m-0 mb-1 text-xs font-medium text-gray-500"

      ul class: "m-0 list-none divide-y divide-gray-100 p-0" do
        pinned_topic_links.each do |topic_link|
          render_pinned_topic_link(topic_link: topic_link)
        end
      end
    end
  end

  private def render_pinned_topic_link(*, topic_link : TopicLink) : Nil
    li class: "flex items-start gap-3 py-1" do
      a(
        title: topic_link.title,
        href: filters.topic_path(id: topic_link.id),
        hx_target: "#forum-content",
        hx_swap: "outerHTML show:top showTarget:body",
        hx_sync: "#forum-content:replace",
        class: "group relative min-w-0 flex-1 text-sm leading-6 font-medium text-[#145591] no-underline"
      ) do
        if unread_topic_ids.includes?(topic_link.id)
          span title: r(".unread").t, class: "absolute -left-4 top-2 h-2 w-2 rounded-full bg-sky-600"
        end

        span topic_link.title, class: "block truncate group-hover:underline"
      end

      span "##{topic_link.id}", class: "shrink-0 text-xs leading-6 text-gray-400"
    end
  end

  private def render_topic_summary(*, topic_summary : TopicSummary) : Nil
    article class: "flex flex-col gap-3 px-6 py-5 transition-colors hover:bg-gray-50 sm:flex-row sm:items-center" do
      div class: "min-w-0 flex-1" do
        h2 class: "relative m-0 text-lg font-semibold" do
          if unread_topic_ids.includes?(topic_summary.id)
            span(
              title: r(".unread").t,
              class: "absolute -left-4 top-2 h-2.5 w-2.5 rounded-full bg-sky-600"
            )
          end

          a(
            topic_summary.title,
            href: filters.topic_path(id: topic_summary.id),
            hx_target: "#forum-content",
            hx_swap: "outerHTML show:top showTarget:body",
            hx_sync: "#forum-content:replace",
            class: "text-[#145591] no-underline hover:underline"
          )

          span "##{topic_summary.id}", class: "ml-2 inline-block text-sm font-normal text-gray-500"

          if topic_summary.pinned?
            span r("common.pinned").t, class: "ml-2 inline-flex rounded-md bg-amber-50 px-2 py-0.5 align-middle text-xs font-medium text-amber-800"
          end

          if topic_summary.closed?
            span r("common.closed").t, class: "ml-2 inline-flex rounded-md bg-gray-100 px-2 py-0.5 align-middle text-xs font-medium text-gray-600"
          end
        end

        para class: "mt-2 mb-0 flex flex-wrap items-center gap-x-1 text-xs text-gray-500" do
          a(
            topic_summary.node.name,
            href: filters.index_path(node: topic_summary.node.slug),
            title: topic_summary.node.name,
            "aria-label": r(".node_label").t(name: topic_summary.node.name),
            hx_target: "#forum-content",
            hx_swap: "outerHTML show:top showTarget:body",
            hx_sync: "#forum-content:replace",
            class: "mr-1 inline-flex items-center rounded border-x-2 bg-gray-100 px-2 py-0.5 font-medium text-gray-600 no-underline hover:bg-gray-200",
            # 颜色使用 style 来设定，可以动态修改.
            style: "border-color: #{topic_summary.node.color}"
          )
          mount(
            Shared::UserName,
            user: topic_summary.user,
            show_login_name: false
          )
          local_time(
            topic_summary.created_at,
            r(".posted_at").t(time: relative_time(topic_summary.created_at))
          )

          if topic_summary.last_reply_user
            span class: "metadata-separator"
            mount Forum::LastReply, topic_summary: topic_summary
          end

          if (edited_at = topic_summary.edited_at)
            span class: "metadata-separator"
            local_time(
              edited_at,
              r(".edited_at").t(time: relative_time(edited_at))
            )
          end
        end
      end

      div class: "flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-gray-500 sm:shrink-0 sm:flex-col sm:items-end" do
        span r(".reply_count").t(count: topic_summary.replies_count), class: "font-medium text-gray-700"
        span r("common.view_count").t(count: topic_summary.view_count)
      end
    end
  end

  private def empty_message : String
    if filters.only_show_unread?
      r(".no_unread_topics").t
    elsif filters.only_show_unanswered?
      r(".no_unanswered_topics").t
    elsif filters.following?
      r(".no_followed_topics").t
    else
      r("common.no_topics").t
    end
  end
end
