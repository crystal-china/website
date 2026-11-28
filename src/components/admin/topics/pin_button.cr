class Admin::Topics::PinButton < BaseComponent
  needs topic : Topic

  def render : Nil
    label = topic.pinned? ? r("common.unpin_topic").t : r("common.pin_topic").t

    button(
      type: "button",
      title: label,
      class: "icon-action-button",
      hx_post: Admin::Topics::UpdatePin.with(id: topic.id, pinned: !topic.pinned?).path,
      hx_target: "this",
      hx_swap: "outerHTML show:none",
      hx_push_url: "false",
      hx_disable: "this"
    ) do
      img(
        src: topic.pinned? ? asset("svgs/actions/pinned.svg") : asset("svgs/actions/pin.svg"),
        alt: label,
        class: "icon-action-image"
      )
    end
  end
end
