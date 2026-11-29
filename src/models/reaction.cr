class Reaction < BaseModel
  table do
    belongs_to user : User
    belongs_to comment : Comment?
    belongs_to doc : Doc?
    belongs_to topic : Topic?
    polymorphic target, associations: [:comment, :doc, :topic]

    column reaction_type : String
  end
end
