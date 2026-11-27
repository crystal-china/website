class Forum::Edit < ForumAction
  get "/forum/:id/edit" do
    topic = TopicQuery.new.id(id).first?

    return head 404 if topic.nil?
    return head 403 unless topic.user_id == current_user.id || current_user.admin?

    html(
      Forum::EditPage,
      topic: topic,
      operation: UpdateTopic.new(topic)
    )
  end
end
