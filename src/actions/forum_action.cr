abstract class ForumAction < BrowserAction
  include Lucky::Paginator::BackendHelpers

  expose nodes

  LATEST_TOPICS_LIMIT = 6

  private def nodes : Array(Node)
    NodeQuery.new.sorted.results
  end

  # 全站最新发布的主题，按编号倒序；回复和编辑不会把旧主题推入卡片。
  private def latest_topics : Array(Topic)
    TopicQuery.new.id.desc_order.limit(LATEST_TOPICS_LIMIT).results
  end

  # 一次取得当前关注／未回复条件下，包含近期未读主题的节点。
  private def unread_node_ids(followed_topics : Bool, *, only_show_unanswered : Bool = false) : Set(Int64)
    me = current_user

    return Set(Int64).new unless me

    topics = TopicQuery.new.recently_unread_by(me.id)
    topics = topics.replies_count(0) if only_show_unanswered

    if followed_topics
      topics = topics.join_topic_follows(followed_topic_query(me.id))
    end

    node_ids_query = topics.distinct.query.select("topics.node_id")

    AppDatabase.query_all(
      node_ids_query.statement,
      args: node_ids_query.args,
      as: Int64
    ).to_set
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
    selected_node_slug : String? = nil,
    followed_topics : Bool = false,
    only_show_unread : Bool = false,
    order_by : String = "desc",
    only_show_unanswered : Bool = false,
    current_user : User? = self.current_user,
  ) : Lucky::Response
    topic = TopicQuery.preload_last_reply_user(topic)
    comment_section = CommentSectionQuery.new.topic_id(topic.id).first
    can_delete_topic = false
    topic_followed = false
    author_followed = false

    if (me = current_user)
      can_delete_topic = me.admin? || (me.id == topic.user_id && topic.replies_count.zero?)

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

    pages, references = paginate(
      references_query,
      per_page: App::DEFAULT_PER_PAGE
    )

    selected_reaction_types = me ? ReactionQuery.new.topic_id(topic.id).user_id(me.id).map(&.reaction_type) : [] of String

    html(
      Forum::ShowPage,
      topic: topic,
      view_count: view_count,
      comment_section: comment_section,
      focused_comment_id: focused_comment_id,
      can_delete_topic: can_delete_topic,
      topic_followed: topic_followed,
      author_followed: author_followed,
      references: references,
      reference_pages: pages,
      selected_reaction_types: selected_reaction_types,
      selected_node_slug: selected_node_slug,
      followed_topics: followed_topics,
      only_show_unread: only_show_unread,
      order_by: order_by,
      only_show_unanswered: only_show_unanswered,
      latest_topics: latest_topics,
      unread_node_ids: unread_node_ids(followed_topics, only_show_unanswered: only_show_unanswered)
    )
  end
end
