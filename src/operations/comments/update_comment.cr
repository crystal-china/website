class UpdateComment < Comment::SaveOperation
  permit_columns content

  # 仅用于本次操作，不写入 Comment；管理员编辑时不能把作者误记为操作者。
  attribute actor_id : Int64

  before_save do
    validate_required content
    edited_at.value = Time.utc if content.changed?
  end

  # 正文变化才发送编辑相关通知。
  after_save do |comment|
    send_content_notifications(comment: comment, actor_id: actor_id.value || comment.user_id)
  end
end
