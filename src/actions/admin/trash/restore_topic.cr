class Admin::Trash::RestoreTopic < AdminAction
  post "/admin/trash/topics/:id/restore" do
    AppDatabase.transaction do
      # 与删除主题、评论计数更新保持一致：先锁评论区，再锁主题。
      CommentThreadQuery.new.topic_id(id).for_update.first?

      topic = TopicQuery.new.only_soft_deleted.id(id).for_update.first?

      return head 404 if topic.nil?

      topic.restore
    end

    flash.success = r(".topic_restored").t

    component Admin::Trash::TopicRestored, flash: flash
  end
end
