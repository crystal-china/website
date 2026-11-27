class Admin::Users::Row < BaseComponent
  needs user : User

  def render : Nil
    tr(id: "admin-user-#{user.id}", class: user.soft_deleted? ? "bg-gray-50" : "hover:bg-gray-50") do
      td class: "px-5 py-4" do
        mount Shared::UserName, user: user
        render_status
      end

      td user.email, class: "max-w-xs px-5 py-4 break-all text-gray-600"

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        local_time(user.created_at, time_in_zone(user.created_at).to_s("%Y-%m-%d"))
      end

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        if !user.hide_online_status? && (last_active_at = user.last_active_at)
          local_time(last_active_at, relative_time(last_active_at))
        else
          text "-"
        end
      end

      td class: "px-5 py-4 text-right" do
        render_actions
      end
    end
  end

  private def render_status : Nil
    div class: "mt-1 flex flex-wrap gap-2 text-xs text-gray-500" do
      if user.super_admin?
        span r("user_roles.super_admin").t
      elsif user.role.admin?
        span r("user_roles.admin").t
      else
        span r("user_roles.member").t
      end

      if user.soft_deleted?
        span r("common.deleted_user").t, class: "text-red-700"
      elsif user.banned?
        span r("admin.users.controls.banned").t, class: "text-amber-700"
      end
    end
  end

  private def render_actions : Nil
    policy = UserPolicy.new(current_user.not_nil!, user)
    button_attributes = {
      type:        "button",
      class:       "form-secondary px-2 py-1 text-xs",
      hx_target:   "#admin-user-#{user.id}",
      hx_swap:     "outerHTML show:none",
      hx_push_url: "false",
      hx_disable:  "this",
    }

    div class: "flex flex-wrap items-center justify-end gap-1" do
      if policy.update?
        link(
          to: ::Users::Edit.with(id: user.id),
          title: r("common.edit").t,
          class: "icon-action-button"
        ) do
          img(
            src: asset("svgs/notifications/edit.svg"),
            alt: r("common.edit").t,
            class: "icon-action-image"
          )
        end
      end

      link(
        r("common.account_history").t,
        to: UserAudits::Index.with(user_id: user.id),
        class: "form-secondary px-3 py-1.5"
      )

      if policy.change_role?
        button(
          user.role.admin? ? r("admin.users.controls.revoke_admin").t : r("admin.users.controls.grant_admin").t,
          button_attributes,
          hx_post: Admin::Users::UpdateRole.with(id: user.id, role: user.role.admin? ? "member" : "admin").path,
          hx_confirm: r("admin.users.controls.confirm_role_change").t
        )
      end

      if policy.ban?
        button(
          user.banned? ? r("admin.users.controls.unban").t : r("admin.users.controls.ban").t,
          button_attributes,
          hx_post: Admin::Users::UpdateBan.with(id: user.id, banned: !user.banned?).path,
          hx_confirm: user.banned? ? r("admin.users.controls.confirm_unban").t : r("admin.users.controls.confirm_ban").t
        )
      end

      if policy.delete?
        button(
          r("common.delete").t,
          button_attributes,
          hx_delete: Admin::Users::Delete.with(id: user.id).path,
          hx_confirm: r("admin.users.controls.confirm_delete").t
        )
      end
    end
  end
end
