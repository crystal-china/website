class Reaction < BaseModel
  table do
    belongs_to user : User
    belongs_to comment : Comment?
    belongs_to doc : Doc?
    polymorphic target, associations: [:comment, :doc]

    column reaction_type : String
  end
end
