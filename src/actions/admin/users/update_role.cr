class Admin::Users::UpdateRole < SuperAdminAction
  param role : String

  post "/admin/users/:id/role" do
    requested_role = User::Role.parse?(role)

    return head 400 if requested_role.nil?

    SetUserRole.run(user_id: id.to_i64, actor: current_user, role: requested_role) do |operation, user|
      if (reason = operation.rejection_reason)
        return head 403 if reason.actor_forbidden?
      end

      return head 500 if user.nil?

      flash.success = r(".role_updated").t

      component(Admin::Users::Updated, user: user, flash: flash)
    end
  end
end
