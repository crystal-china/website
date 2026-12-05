# 从后台主题列表软删除主题，成功后由 HTMX 直接移除当前行。
class Admin::Topics::Delete < AdminAction
  delete "/admin/topics/:id" do
    topic = TopicQuery.find(id)

    DeleteTopic.delete!(topic, actor_id: current_user.id)
    head 200
  end
end
