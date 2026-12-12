class TopicListItem < BaseModel
  # 相比完整 Topic，不读取这些字段：

  # content
  # content_html
  # reaction_counts
  # score
  # updated_at
  # soft_deleted_at
  # space_id
  # closed_by_id
  # last_reply_id

  view :topics do
    column id : Int64
    column title : String
    column created_at : Time
    column edited_at : Time?
    column closed_at : Time?
    column pinned_at : Time?
    column view_count : Int32
    column replies_count : Int32
    column last_active_at : Time

    belongs_to user : User
    belongs_to node : Node
    belongs_to last_reply_user : User?
  end

  def pinned? : Bool
    !pinned_at.nil?
  end

  def closed? : Bool
    !closed_at.nil?
  end
end
