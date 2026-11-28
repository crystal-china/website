class Admin::Users::Delete < AdminAction
  delete "/admin/users/:id" do
    DeleteUser.run(user_id: id.to_i64, actor: current_user) do |operation, user|
      if (reason = operation.rejection_reason)
        return head 403 if reason.actor_forbidden?
      end

      return head 500 if user.nil?

      flash.success = r(".user_deleted").t

      component(Admin::Users::Updated, user: user, flash: flash)
    end
  end
end
