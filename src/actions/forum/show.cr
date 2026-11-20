class Forum::Show < ForumAction
  include Auth::AllowGuests
  include ViewCounting

  param node : String?
  param following : Bool = false
  param only_show_unread : Bool = false

  get "/forum/:id" do
    topic = TopicQuery.new.id(id).preload_user.preload_node.first?

    if topic.nil?
      return html_with_status(
        Errors::ContentUnavailablePage,
        404,
        content_name: r("common.topic").t
      )
    end

    view_count = record_view(topic)

    render_topic(
      topic,
      view_count: view_count,
      selected_node_slug: node,
      followed_topics: following,
      only_show_unread: only_show_unread
    )
  end
end
