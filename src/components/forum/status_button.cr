class Forum::StatusButton < BaseComponent
  needs topic : Topic

  def render : Nil
    span id: "topic-#{topic.id}-status-button", class: "contents" do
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
      label,
      type: "button",
      class: "action-button action-button-neutral h-8",
      hx_post: Forum::UpdateStatus.with(id: topic.id, status: status).path,
      hx_swap: "none",
      hx_disable: "this"
    )
  end
end
