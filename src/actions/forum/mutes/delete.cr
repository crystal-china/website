class Forum::Mutes::Delete < BrowserAction
  delete "/forum/:topic_id/mute" do
    topic = TopicQuery.find(topic_id)
    TopicMuteQuery.new.topic_id(topic.id).user_id(current_user.id).delete

    component(
      Forum::MuteButton,
      topic: topic,
      muted: false
    )
  end
end
