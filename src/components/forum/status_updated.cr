class Forum::StatusUpdated < BaseComponent
  needs topic : Topic
  needs flash : Lucky::FlashStore

  # 更新主题状态相关区域，保留已经加载的评论、子回复和分页。
  # 前台、后台共用此响应，HTMX 只更新当前页面存在的目标。
  def render : Nil
    # 前台、后台共用：详情页操作区或后台列表中的关闭／重开按钮。
    tag(
      "hx-partial",
      hx_target: "#topic-#{topic.id}-status-button",
      hx_swap: "outerHTML show:none"
    ) do
      mount Forum::StatusButton, topic: topic
    end

    # 仅前台：评论列表下方的输入框或主题关闭说明。
    tag(
      "hx-partial",
      hx_target: "#topic-#{topic.id}-reply-form",
      hx_swap: "outerHTML show:none"
    ) do
      mount(
        Forum::ReplyForm,
        topic: topic,
        comment_thread_id: topic.comment_thread.not_nil!.id
      )
    end

    # 仅后台：主题列表中的“开放／关闭”状态文字。
    # 前台没有这个目标，HTMX 会忽略它。代价只是多传一点 HTML，不会产生额外请求。
    tag(
      "hx-partial",
      hx_target: "#topic-#{topic.id}-status",
      hx_swap: "innerHTML show:none"
    ) do
      text topic.closed? ? r("admin.topics.index_page.closed").t : r("common.open").t
    end

    # 前台、后台共用：页面右上角的操作结果提示。
    tag(
      "hx-partial",
      hx_target: "#page-flash",
      hx_swap: "innerHTML show:none"
    ) do
      mount Shared::FlashMessages, flash: flash
    end
  end
end
