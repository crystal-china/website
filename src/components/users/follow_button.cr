class Users::FollowButton < BaseComponent
  needs user : User
  needs followed : Bool

  def render : Nil
    me = current_user

    return if me.nil? || me.id == user.id || user.soft_deleted?

    options = if followed?
                {hx_delete: Users::Follows::Delete.with(user_id: user.id).path}
              else
                {hx_post: Users::Follows::Create.with(user_id: user.id).path}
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

      # 作者卡片通过外层样式显示状态文字，其他位置只显示图标。
      span followed? ? r(".followed").t : r(".follow").t, class: "hidden text-sm font-medium"
    end
  end
end
