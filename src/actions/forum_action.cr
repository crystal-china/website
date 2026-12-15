abstract class ForumAction < BrowserAction
  include Lucky::Paginator::BackendHelpers

  expose nodes

  LATEST_TOPICS_LIMIT = 6

  private def nodes : Array(Node)
    NodeQuery.new.sorted.results
  end

  # 一次取得当前关注／未回复条件下，包含近期未读主题的节点。
  private def unread_node_ids(*, filters : Forum::Filters) : Set(Int64)
    me = current_user

    return Set(Int64).new unless me

    topics = TopicQuery.new.recently_unread_by(me.id)
    topics = topics.replies_count(0) if filters.only_show_unanswered?

    if filters.following?
      topics = topics.join_topic_follows(followed_topic_query(me.id))
    end

    TopicNodeId.from_query(source: topics.distinct).map(&.node_id).to_set
  end

  private def render_saved_topic(topic : Topic) : Lucky::Response
    path = Forum::Show.with(id: topic.id).path
    topic = TopicQuery.new.id(topic.id).preload_user.preload_node.first

    context.response.headers["X-Draft-Saved"] = "true"
    context.response.headers["HX-Push-Url"] = path

    # 保存时可能产生 @自己的通知，直接返回的详情页需使用更新后的铃铛计数。
    render_topic(topic, current_user: current_user.try(&.reload))
  end

  # html 的 expose 使用同名参数；保存后传入新对象，普通访问沿用当前用户。
  private def render_topic(
    topic : Topic,
    *,
    view_count : Int32 = topic.view_count,
    focused_comment_id : Int64? = nil,
    filters : Forum::Filters = Forum::Filters.new,
    current_user : User? = self.current_user,
  ) : Lucky::Response
    topic = TopicQuery.preload_last_reply_user(topic)
    comment_section = CommentSectionQuery.new.topic_id(topic.id).first
    can_delete_topic = false
    topic_followed = false
    author_followed = false
    topic_muted = false

    if (me = current_user)
      can_delete_topic = me.admin? || (me.id == topic.user_id && topic.replies_count.zero?)
      topic_muted = TopicMuteQuery.new.topic_id(topic.id).user_id(me.id).any?

      if me.id != topic.user_id
        topic_followed = my_followed_topic_query(topic.id).any?
        author_followed = my_followed_user_query(topic.user_id).any?
      end
    end

    if me
      AppDatabase.transaction do
        # 浏览主题才同步通知；新增主题／评论的 callback 只记录阅读位置。
        if me.unread_notifications_count > 0
          notifications = NotificationQuery.new.user_id(me.id).unread_in_topic(
            topic.id,
            last_read_reply_id: topic.last_reply_id
          )
          read_count = notifications.update(read_at: Time.utc)

          # trigger 已更新计数，页面和铃铛必须使用新对象。
          current_user = me.reload if read_count > 0
        end

        TopicReading.mark_as_read(
          topic_id: topic.id,
          user_id: me.id,
          last_reply_id: topic.last_reply_id
        )
      end
    end

    references_query = TopicReferenceQuery.new
      .topic_id(topic.id)
      .publicly_visible
      .created_at.desc_order
      .id.desc_order
      .preload_source_topic(&.preload_user)
      .preload_source_comment(&.preload_user)

    pages, references_query = paginate(
      references_query,
      per_page: App::DEFAULT_PER_PAGE
    )

    references = if pages.item_count.zero?
                   [] of TopicReference
                 else
                   references_query.results
                 end

    selected_reaction_types = me ? ReactionQuery.new.topic_id(topic.id).user_id(me.id).map(&.reaction_type) : [] of String

    html(
      Forum::ShowPage,
      topic: topic,
      view_count: view_count,
      comment_section: comment_section,
      focused_comment_id: focused_comment_id,
      can_delete_topic: can_delete_topic,
      topic_followed: topic_followed,
      topic_muted: topic_muted,
      author_followed: author_followed,
      references: references,
      reference_pages: pages,
      selected_reaction_types: selected_reaction_types,
      filters: filters,
      latest_topic_links: latest_topic_links,
      unread_node_ids: unread_node_ids(filters: filters)
    )
  end

  # 全站最新发布的主题，按编号倒序；回复和编辑不会把旧主题推入卡片。
  private def latest_topic_links : Array(TopicLink)
    topics = TopicQuery.new.id.desc_order.limit(LATEST_TOPICS_LIMIT)

    # 使用 topic links view, 确保值返回所需的字段。（无须查询当前不需要的 topic 内容以及 render html
    TopicLink.from_query(source: topics).results
  end
end
