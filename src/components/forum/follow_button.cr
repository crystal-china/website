class Forum::FollowButton < BaseComponent
  needs topic : Topic
  needs followed : Bool

  def render : Nil
    options = if followed?
                {hx_delete: Forum::Follows::Delete.with(topic_id: topic.id).path}
              else
                {hx_post: Forum::Follows::Create.with(topic_id: topic.id).path}
              end

    button(
      options,
      type: "button",
      class: "icon-action-button",
      title: followed? ? r(".unfollow_help").t : r(".follow_help").t,
      hx_target: "this",
      hx_swap: "outerHTML",
      hx_push_url: "false",
      hx_disable: "this"
    ) do
      img(
        src: followed? ? asset("svgs/actions/followed.svg") : asset("svgs/actions/follow.svg"),
        alt: followed? ? r(".followed").t : r(".follow").t,
        class: "icon-action-image"
      )
    end
  end
end
