class SetTopicPin < Avram::Operation
  needs topic_id : Int64
  needs actor : User
  needs pinned : Bool

  enum RejectionReason
    ActorForbidden
  end

  getter rejection_reason : RejectionReason?

  # 管理员置顶或取消置顶主题；重复请求同一状态时保留原置顶时间和顺序。
  def run : Topic?
    unless actor.admin?
      @rejection_reason = RejectionReason::ActorForbidden

      return nil
    end

    updated_topic : Topic? = nil

    transaction_committed = AppDatabase.transaction do
      topic = TopicQuery.new.id(topic_id).for_update.first

      updated_topic = if topic.pinned? == pinned
                        topic
                      else
                        Topic::SaveOperation.update!(topic, pinned_at: pinned ? Time.utc : nil)
                      end
    end

    return nil unless transaction_committed

    updated_topic
  end
end
