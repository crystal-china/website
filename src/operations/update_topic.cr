class UpdateTopic < Topic::SaveOperation
  permit_columns node_id, title, content

  # 仅用于本次操作，不写入 Topic；Action 从当前登录用户传入，不能信任表单中的操作者。
  attribute actor_id : Int64

  before_save do
    validate_required node_id, title, content
    edited_at.value = Time.utc if title.changed? || content.changed?
  end

  after_save do |topic|
    update_node_topic_counts(topic) if node_id.changed?

    send_content_notifications(topic: topic, actor_id: actor_id.value || topic.user_id)
  end

  private def update_node_topic_counts(topic : Topic) : Nil
    AppDatabase.exec(
      <<-SQL,
        UPDATE nodes
        SET topics_count = topics_count + (CASE WHEN id = $1 THEN -1 ELSE 1 END)
        WHERE id IN ($1, $2)
        SQL
      node_id.original_value.not_nil!,
      topic.node_id
    )
  end
end
