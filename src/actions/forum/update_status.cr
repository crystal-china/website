class Forum::UpdateStatus < ForumAction
  param status : String

  # 按指定状态关闭或重开主题，局部更新按钮、评论输入区和状态提示。
  # 前台主题详情页和后台主题列表共用此 Action。
  post "/forum/:id/status" do
    target_status = case status
                    when "open"   then :open
                    when "closed" then :closed
                    else
                      return head 400
                    end

    # 前台、后台共用：执行关闭／重开主题，并检查操作者权限。
    topic = SetTopicStatus.run(
      topic_id: id.to_i64,
      actor: current_user,
      status: target_status
    ) do |operation, updated_topic|
      if (reason = operation.rejection_reason)
        return head 403 if reason.forbidden?
        return head 404 if reason.target_unavailable?
        return head 400 if reason.invalid_status?
      end

      return head 500 if updated_topic.nil?

      updated_topic
    end

    # 为前台评论输入区预加载评论区；由于响应共用，后台请求也会执行这一步。
    topic = TopicQuery.preload_comment_thread(topic)
    flash.success = topic.closed? ? r("common.topic_closed").t : r("common.topic_reopened").t

    component(
      Forum::TopicClosedOrReopened,
      topic: topic,
      flash: flash
    )
  end
end
