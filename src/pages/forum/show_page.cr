class Forum::ShowPage < ForumLayout
  include MarkdownFormatter

  needs topic : Topic
  needs view_count : Int32
  needs comment_thread : CommentThread
  needs can_delete_topic : Bool
  needs topic_followed : Bool
  needs author_followed : Bool
  needs selected_node_slug : String? = nil

  def page_title : String
    topic.title
  end

  def canonical_url : String
    "#{Lucky::RouteHelper.settings.base_uri}#{Forum::Show.with(id: topic.id).path}"
  end

  def forum_content : Nil
    article class: "mx-auto w-full max-w-[90ch]" do
      header class: "border-b border-gray-200 pb-5" do
        h1 topic.title, class: "m-0 break-words text-3xl font-semibold tracking-tight text-gray-900"

        div class: "mt-3 flex flex-wrap items-center justify-between gap-x-4 gap-y-3" do
          para class: "m-0 min-w-0 flex-1 basis-full text-sm leading-7 text-gray-500 sm:basis-0" do
            link(
              topic.node.name,
              to: Forum::Index.with(
                node: topic.node.slug,
                following: followed_topics? ? true : nil,
                only_show_unread: only_show_unread? ? true : nil
              ),
              hx_target: "#forum-content",
              hx_swap: "outerHTML show:top showTarget:body",
              hx_sync: "#forum-content:replace",
              class: "font-medium text-[#145591] no-underline hover:text-[#0f477b] hover:underline"
            )
            text " · "
            mount Shared::UserName, user: topic.user
            text " · "
            local_time(
              topic.created_at,
              r(".posted_at").t(time: relative_time(topic.created_at))
            )
            text " · "
            text r("common.view_count").t(count: view_count)

            if (edited_at = topic.edited_at)
              text " · "
              local_time(
                edited_at,
                r(".edited_at").t(time: relative_time(edited_at))
              )
            end

            mount Forum::LastReply, topic: topic
          end

          if (me = current_user)
            div class: "ml-auto flex shrink-0 items-center gap-1" do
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
        raw(topic.content_html || user_markdown(topic.content))
      end

      # 根据输入区的关闭标记隐藏回复按钮，包括后续异步加载的评论；切换时无须重载评论列表。
      section(
        id: "form_with_comments",
        class: "mt-10 space-y-6 [&:has([data-topic-closed])_[data-comment-reply]]:hidden"
      ) do
        show_comments_when_revealed(comment_thread.id)

        mount(
          Forum::ReplyForm,
          topic: topic,
          comment_thread_id: comment_thread.id
        )
      end
    end

    mount Comments::Dialog
  end

  private def current_node : Node?
    # 左侧导航保留进入详情前的节点筛选；主题所属分类仍由标题下的链接显示。
    nodes.find { |node| node.slug == selected_node_slug }
  end

  private def show_right_sidebar? : Bool
    true
  end

  private def render_right_sidebar : Nil
    mount(
      Forum::AuthorCard,
      user: topic.user,
      followed: author_followed?
    )
  end
end
