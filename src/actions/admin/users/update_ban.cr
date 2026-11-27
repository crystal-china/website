class Admin::Users::UpdateBan < AdminAction
  param banned : Bool

  post "/admin/users/:id/ban" do
    BanOrUnbanUser.run(user_id: id.to_i64, actor: current_user, banned: banned) do |operation, user|
      if (reason = operation.rejection_reason)
        return head 403 if reason.actor_forbidden?
      end

      return head 500 if user.nil?

      flash.success = user.banned? ? r(".user_banned").t : r(".user_unbanned").t

      component(Admin::Users::Updated, user: user, flash: flash)
    end
  end
end
