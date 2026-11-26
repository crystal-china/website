class TopicReference < BaseModel
  table do
    belongs_to topic : Topic
    belongs_to source_topic : Topic?
    belongs_to source_comment : Comment?
  end
end
