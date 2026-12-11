class Forum::Show < ForumAction
  include Auth::AllowGuests
  include ViewCounting

  param node : String?
  param following : Bool = false
  param only_show_unread : Bool = false
  param order_by : String = "desc"
  param only_show_unanswered : Bool = false

  get "/forum/:id" do
    return error_response(status: 400) unless order_by.in?({"asc", "desc", "score"})

    topic = TopicQuery.new.id(id).preload_user.preload_node.first?

    if topic.nil?
      return html_with_status(
        Errors::ContentUnavailablePage,
        404,
        content_name: r("common.topic").t
      )
    end

    view_count = record_view(topic)

    # 普通打开已读过的主题时，从第一条未读回复继续；评论链接使用它明确指定的位置。
    if (me = current_user) && params.get?(:comment_id).nil?
      focused_comment_id = TopicReading.first_unread_reply_id(
        user_id: me.id,
        topic: topic
      )
    end

    render_topic(
      topic,
      view_count: view_count,
      focused_comment_id: focused_comment_id,
      selected_node_slug: node,
      followed_topics: following,
      only_show_unread: only_show_unread,
      order_by: order_by,
      only_show_unanswered: only_show_unanswered
    )
  end
end
