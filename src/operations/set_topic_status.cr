class SetTopicStatus < Avram::Operation
  needs topic_id : Int64
  needs actor : User
  needs status : Symbol

  enum RejectionReason
    Forbidden
    TargetUnavailable
    InvalidStatus
  end

  getter rejection_reason : RejectionReason?

  # 将主题设为指定的开放或关闭状态；作者只能重开自己关闭的主题，管理员可重开任何主题。
  def run : Topic?
    unless status.in?(:open, :closed)
      @rejection_reason = RejectionReason::InvalidStatus

      return nil
    end

    updated_topic : Topic? = nil

    transaction_committed = AppDatabase.transaction do
      topic = TopicQuery.new.id(topic_id).for_update.first?

      if topic.nil?
        @rejection_reason = RejectionReason::TargetUnavailable

        AppDatabase.rollback
      end

      closed = status == :closed
      # 表示当前操作者有没有权限执行这次请求的动作。
      allowed = closed ? topic.can_close?(actor) : topic.can_reopen?(actor)

      unless allowed
        @rejection_reason = RejectionReason::Forbidden

        AppDatabase.rollback
      end

      # 比较当前状态和请求的目标状态：
      if topic.closed? == closed
        updated_topic = topic
      else
        updated_topic = Topic::SaveOperation.update!(
          topic,
          closed_at: closed ? Time.utc : nil,
          closed_by_id: closed ? actor.id : nil
        )
      end
    end

    return nil unless transaction_committed

    updated_topic
  end
end
