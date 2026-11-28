class Forum::TopicClosedOrReopened < BaseComponent
  needs topic : Topic
  needs flash : Lucky::FlashStore

  # 更新主题状态相关区域，保留已经加载的评论、子回复和分页。
  # 前台、后台共用此响应，HTMX 只更新当前页面存在的目标。
  def render : Nil
    # 关闭／重开按钮。
    tag(
      "hx-partial",
      hx_target: "#topic-#{topic.id}-status-button",
      hx_swap: "outerHTML show:none"
    ) do
      mount Forum::StatusButton, topic: topic
    end

    # 评论列表下方的输入框或主题关闭说明。
    tag(
      "hx-partial",
      hx_target: "#topic-#{topic.id}-reply-form",
      hx_swap: "outerHTML show:none"
    ) do
      mount(
        Forum::ReplyForm,
        topic: topic,
        comment_section_id: topic.comment_section.not_nil!.id
      )
    end

    # 页面右上角的操作结果提示。
    tag(
      "hx-partial",
      hx_target: "#page-flash",
      hx_swap: "innerHTML show:none"
    ) do
      mount Shared::FlashMessages, flash: flash
    end
  end
end
