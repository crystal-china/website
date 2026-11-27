# 从后台主题列表删除主题，沿用现有软删除业务，成功后由 HTMX 返回筛选列表。
class Admin::Topics::Delete < AdminAction
  param q : String = ""
  param login_name : String = ""
  param node_id : Int64?

  delete "/admin/topics/:id" do
    topic = TopicQuery.new.id(id).first?

    return head 404 if topic.nil?

    DeleteTopic.delete!(topic, actor_id: current_user.id)
    flash.success = r("forum.delete.topic_deleted").t

    context.response.headers["HX-Redirect"] = Admin::Topics::Index.with(
      q: q.presence,
      login_name: login_name.presence,
      node_id: node_id
    ).path

    head 200
  end
end
