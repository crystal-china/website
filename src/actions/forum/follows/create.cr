class Forum::Follows::Create < BrowserAction
  post "/forum/:topic_id/follow" do
    topic = TopicQuery.new.id(topic_id).first?
    me = current_user

    return head 404 if topic.nil?
    return head 403 if topic.user_id == me.id

    SaveTopicFollow.upsert!(topic_id: topic.id, follower_id: me.id)

    component(
      Forum::FollowButton,
      topic: topic,
      followed: true,
    )
  end
end
