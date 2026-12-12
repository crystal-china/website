class Forum::Mutes::Create < BrowserAction
  post "/forum/:topic_id/mute" do
    topic = TopicQuery.find(topic_id)
    SaveTopicMute.upsert!(topic_id: topic.id, user_id: current_user.id)

    component(
      Forum::MuteButton,
      topic: topic,
      muted: true
    )
  end
end
