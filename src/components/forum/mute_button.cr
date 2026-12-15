class Forum::MuteButton < BaseComponent
  needs topic : Topic
  needs muted : Bool

  def render : Nil
    options = if muted?
                {hx_delete: Forum::Mutes::Delete.with(topic_id: topic.id).path}
              else
                {hx_post: Forum::Mutes::Create.with(topic_id: topic.id).path}
              end

    button(
      options,
      id: "topic-#{topic.id}-mute-button",
      type: "button",
      class: "icon-action-button",
      title: muted? ? r(".unmute_help").t : r(".mute_help").t,
      hx_target: "this",
      hx_swap: "outerHTML show:none",
      hx_push_url: "false",
      hx_disable: "this"
    ) do
      img(
        src: muted? ? asset("svgs/actions/unmute.svg") : asset("svgs/actions/mute.svg"),
        alt: muted? ? r(".unmute_help").t : r(".mute_help").t,
        class: "pointer-events-none h-4 w-4"
      )
    end
  end
end
