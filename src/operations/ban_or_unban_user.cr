class BanOrUnbanUser < Avram::Operation
  needs user_id : Int64
  needs actor : User
  needs banned : Bool

  enum RejectionReason
    TargetUnavailable
    ActorForbidden
  end

  getter rejection_reason : RejectionReason?

  # 封禁或解封账号，保留其角色和内容；状态变化时轮换会话版本并记录操作者。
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

      unless UserPolicy.new(current_actor, target).ban?
        @rejection_reason = :actor_forbidden

        AppDatabase.rollback
      end

      if target.banned? == banned
        updated_user = target
      else
        updated_user = User::SaveOperation.update!(
          target,
          banned_at: banned ? Time.utc : nil,
          session_version: Random::Secure.hex(32)
        )

        SaveUserAudit.create!(
          user_id: target.id,
          actor_id: actor.id,
          kind: banned ? UserAudit::Kind::Banned : UserAudit::Kind::Unbanned
        )
      end
    end

    return nil unless transaction_committed

    ONLINE_PRESENCE.hide(user_id) if banned

    updated_user
  end
end
