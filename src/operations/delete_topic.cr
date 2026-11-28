class DeleteTopic < Topic::DeleteOperation
  attribute actor_id : Int64

  # 先锁评论区再删除主题，与评论计数更新保持相同的加锁顺序。
  def delete : Bool
    deleted = false

    transaction_committed = AppDatabase.transaction do
      CommentSectionQuery.new.topic_id(record.id).for_update.first?

      deleted = super

      AppDatabase.rollback unless deleted
    end

    transaction_committed && deleted
  end

  after_delete do |topic|
    NotificationDelivery.deleted_by_admin(topic, actor_id.value || topic.user_id)
  end
end
