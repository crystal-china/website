class SaveTopicMute < TopicMute::SaveOperation
  upsert_lookup_columns :topic_id, :user_id
end
