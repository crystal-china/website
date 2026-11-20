class Forum::StatusButton < BaseComponent
  needs topic : Topic

  def render : Nil
    span(
      id: "topic-#{topic.id}-status-button",
      data_topic_status: topic.closed? ? "closed" : "open",
      class: "contents"
    ) do
      render_button
    end
  end

  private def render_button : Nil
    me = current_user

    return if me.nil?

    if topic.closed?
      return unless topic.can_reopen?(me)

      label = r("common.reopen_topic").t
      status = "open"
    else
      return unless topic.can_close?(me)

      label = r("common.close_topic").t
      status = "closed"
    end

    button(
      type: "button",
      title: label,
      class: "icon-action-button",
      hx_post: Forum::UpdateStatus.with(id: topic.id, status: status).path,
      hx_swap: "none",
      hx_disable: "this"
    ) do
      img(
        src: topic.closed? ? asset("svgs/actions/locked.svg") : asset("svgs/actions/lock.svg"),
        alt: label,
        class: "icon-action-image"
      )
    end
  end
end
