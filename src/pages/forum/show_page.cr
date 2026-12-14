class Forum::ShowPage < ForumLayout
  include MarkdownFormatter

  needs nodes : Array(Node)
  needs filters : Forum::Filters = Forum::Filters.new
  needs unread_node_ids : Set(Int64) = Set(Int64).new
  needs latest_topic_links : Array(TopicLink) = [] of TopicLink
  needs topic : Topic
  needs view_count : Int32
  needs comment_section : CommentSection
  needs can_delete_topic : Bool
  needs topic_followed : Bool
  needs topic_muted : Bool = false
  needs author_followed : Bool
  needs references : Array(TopicReference)
  needs reference_pages : Lucky::Paginator
  needs selected_reaction_types : Array(String)
  needs focused_comment_id : Int64? = nil

  def page_title : String
    topic.title
  end

  def canonical_url : String
    "#{Lucky::RouteHelper.settings.base_uri}#{Forum::Show.with(id: topic.id).path}"
  end

  def forum_content : Nil
    # 左侧导航保留进入详情前的节点筛选；主题所属分类仍由标题下的链接显示。
    navigation_node = nodes.find { |node| node.slug == filters.node_slug }

    div class: "flex flex-col items-start gap-6 lg:flex-row" do
      mount(
        Forum::NodeNavigation,
        nodes: nodes,
        node: navigation_node,
        filters: filters,
        unread_node_ids: unread_node_ids
      )

      div class: "relative w-full min-w-0 max-w-[90ch] flex-1" do
        render_topic

        mount Forum::RightSidebar do
          mount(
            Forum::AuthorCard,
            user: topic.user,
            followed: author_followed?
          )

          mount(
            Shared::ScoreCard,
            id: "topic-#{topic.id}-score",
            score: topic.score
          )

          mount(
            Forum::LatestTopics,
            topic_links: latest_topic_links,
            node: navigation_node,
            filters: filters
          )
        end
      end
    end
  end

  private def render_topic : Nil
    scroll_to_topic_start_without_reloading_script = <<-HYPER
on click
  halt the event
  scroll to the top of <body/> smoothly
end
HYPER

    article class: "w-full" do
      # 桌面将顶部留白也并入置顶区域，保持标题和用户信息滚动前后的位置不变。
      header class: "border-b border-gray-200 bg-[#F4F6F8] pb-5 lg:sticky lg:top-[var(--navbar-height)] lg:z-30 lg:-mt-[var(--page-gap)] lg:pt-[var(--page-gap)]" do
        h1 class: "m-0 text-3xl font-semibold tracking-tight break-words text-gray-900" do
          a(
            topic.title,
            href: "#",
            hx_boost: "false",
            script: scroll_to_topic_start_without_reloading_script,
            class: "block text-inherit no-underline hover:text-[#145591]"
          )
        end

        div class: "mt-3 flex flex-wrap items-center justify-between gap-x-4 gap-y-2" do
          para class: "m-0 flex min-w-0 flex-1 basis-full flex-wrap items-center gap-x-2 gap-y-1 text-xs leading-6 text-gray-500 sm:basis-0" do
            render_back_button

            a(
              topic.node.name,
              href: filters.index_path(node: topic.node.slug),
              hx_target: "#forum-content",
              hx_swap: "outerHTML show:top showTarget:body",
              hx_sync: "#forum-content:replace",
              class: "mr-1 inline-flex items-center rounded border-x-2 bg-gray-100 px-2 py-0.5 font-medium text-gray-600 no-underline hover:bg-gray-200",
              style: "border-color: #{topic.node.color}"
            )

            span class: "inline-flex flex-wrap items-baseline gap-x-1" do
              mount(
                Shared::UserName,
                user: topic.user,
                show_login_name: false
              )
              local_time(
                topic.created_at,
                r(".posted_at").t(time: relative_time(topic.created_at))
              )

              if (edited_at = topic.edited_at)
                mount(
                  Shared::EditHistory,
                  record: topic,
                  label: r(".edited_at").t(time: relative_time(edited_at))
                )
              end
            end

            if (replier = topic.last_reply_user)
              span class: "metadata-separator"
              span class: "inline-flex items-baseline gap-x-1" do
                text r("forum.index_page.last_reply").t
                mount(
                  Shared::UserName,
                  user: replier,
                  show_login_name: false
                )
                local_time(
                  topic.last_active_at,
                  r("forum.index_page.replied_at").t(time: relative_time(topic.last_active_at))
                )
              end
            end

            span class: "metadata-separator"
            span r("common.view_count").t(count: view_count), class: "whitespace-nowrap"
          end

          if (me = current_user)
            div class: "ml-auto flex shrink-0 items-center gap-0" do
              mount Forum::MuteButton, topic: topic, muted: topic_muted?

              if me.id != topic.user_id
                mount(
                  Forum::FollowButton,
                  topic: topic,
                  followed: topic_followed?,
                )
              end

              mount(
                Forum::TopicControls,
                topic: topic,
                can_delete_topic: can_delete_topic?
              )
            end
          end
        end
      end

      div class: "prose-neutral my-8 max-w-none prose text-base leading-7 text-gray-900" do
        raw(topic.content_html || user_markdown(topic.content, formatter: formatter))
      end

      render_topic_reactions

      mount(
        Forum::References,
        references: references,
        pages: reference_pages
      )

      # 根据输入区的关闭标记隐藏回复按钮，包括后续异步加载的评论；切换时无须重载评论列表。
      section(
        id: "form_with_comments",
        class: "mt-10 space-y-6 [&:has([data-topic-closed])_[data-comment-reply]]:hidden"
      ) do
        mount(
          Forum::ReplyForm,
          topic: topic,
          comment_section_id: comment_section.id
        )

        mount(
          Comments::Placeholder,
          comment_section_id: comment_section.id,
          focused_comment_id: focused_comment_id
        )
      end
    end

    mount Comments::Dialog
  end

  private def render_topic_reactions : Nil
    div(
      id: "topic-#{topic.id}-reactions",
      class: "mb-8 flex flex-wrap items-center gap-x-1 gap-y-2 text-sm"
    ) do
      mount(
        Shared::ReactionButtons,
        topic_id: topic.id,
        reaction_counts_hash: Hash(String, Int32).from_json(topic.reaction_counts.to_json),
        selected_reaction_types: selected_reaction_types
      )
    end
  end

  # 返回上一页；没有历史记录时，进入保留当前筛选条件的主题列表。
  private def render_back_button : Nil
    fallback_list_path = filters.index_path

    # 有历史记录：go back，返回上一页，通常也能恢复列表滚动位置。
    # 没有历史记录：跳转到 fallback_list_path
    return_to_previous_page_or_topic_list_script = <<-HYPER
on click
  if window.history.length > 1
    go back
  else
    go to url #{fallback_list_path.to_json}
  end
end
HYPER

    button(
      type: "button",
      title: r("common.back").t,
      class: "inline-flex h-8 w-8 shrink-0 cursor-pointer items-center justify-start rounded-md border-0 bg-transparent p-0 text-gray-500 hover:bg-gray-100 hover:text-gray-900",
      script: return_to_previous_page_or_topic_list_script
    ) do
      img src: asset("svgs/actions/back.svg"), alt: r("common.back").t, class: "h-5.5 w-5.5 opacity-60"
    end
  end
end
