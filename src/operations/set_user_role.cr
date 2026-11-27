class SetUserRole < Avram::Operation
  needs user_id : Int64
  needs actor : User
  needs role : User::Role

  enum RejectionReason
    TargetUnavailable
    ActorForbidden
  end

  getter rejection_reason : RejectionReason?

  # 超级管理员授予或撤销数据库管理员身份，并使目标账号的旧登录凭据失效。
  def run : User?
    target = UserQuery.new.id(user_id).only_kept.first?

    if target.nil?
      @rejection_reason = :target_unavailable

      return nil
    end

    updated_user : User? = nil
    transaction_committed = AppDatabase.transaction do
      target = UserQuery.new.id(user_id).for_update.first
      current_actor = UserQuery.find(actor.id)

      unless UserPolicy.new(current_actor, target).change_role?
        @rejection_reason = :actor_forbidden

        AppDatabase.rollback
      end

      if target.role == role
        updated_user = target
      else
        updated_user = User::SaveOperation.update!(target, role: role, session_version: Random::Secure.hex(32))

        SaveUserAudit.create!(
          user_id: target.id,
          actor_id: actor.id,
          kind: :role_changed,
          from: target.role.to_s.underscore,
          to: role.to_s.underscore
        )
      end
    end

    return nil unless transaction_committed

    updated_user
  end
end
