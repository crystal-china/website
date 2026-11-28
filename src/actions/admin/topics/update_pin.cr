# 后台主题列表设置置顶状态，仅替换当前按钮，保留列表筛选和分页位置。
class Admin::Topics::UpdatePin < AdminAction
  param pinned : Bool

  post "/admin/topics/:id/pin" do
    SetTopicPin.run(topic_id: id.to_i64, actor: current_user, pinned: pinned) do |operation, topic|
      if (reason = operation.rejection_reason)
        return head 403 if reason.actor_forbidden?
      end

      return head 500 if topic.nil?

      component Admin::Topics::PinButton, topic: topic
    end
  end
end
