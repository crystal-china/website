class TopicMute < BaseModel
  table do
    belongs_to topic : Topic
    belongs_to user : User
  end
end
