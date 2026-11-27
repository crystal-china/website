class DeleteUser < Avram::Operation
  needs user_id : Int64
  needs actor : User

  enum RejectionReason
    TargetUnavailable
    ActorForbidden
  end

  getter rejection_reason : RejectionReason?

  # 软删除账号并撤销旧登录凭据，保留主题、评论及其作者关联，不物理删除 User。
  def run : User?
    target = UserQuery.new.id(user_id).only_kept.first?

    if target.nil?
      @rejection_reason = :target_unavailable

      return nil
    end

    deleted_user : User? = nil
    transaction_committed = AppDatabase.transaction do
      target = UserQuery.new.id(user_id).for_update.first
      current_actor = UserQuery.find(actor.id)

      unless UserPolicy.new(current_actor, target).delete?
        @rejection_reason = :actor_forbidden

        AppDatabase.rollback
      end

      deleted_user = User::SaveOperation.update!(
        target,
        soft_deleted_at: Time.utc,
        session_version: Random::Secure.hex(32)
      )

      SaveUserAudit.create!(user_id: target.id, actor_id: actor.id, kind: :deleted)
    end

    return nil unless transaction_committed

    ONLINE_PRESENCE.hide(user_id)

    deleted_user
  end
end
