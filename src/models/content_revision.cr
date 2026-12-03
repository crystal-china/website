class ContentRevision < BaseModel
  table do
    belongs_to topic : Topic?
    belongs_to comment : Comment?
    belongs_to editor : User?

    column title : String?
    column content : String
  end
end
