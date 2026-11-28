class CreateRootComment < Avram::Operation
  needs comment_section : CommentSection
  needs user_id : Int64
  needs content : String

  enum RejectionReason
    TargetUnavailable
    TopicClosed
  end

  getter rejection_reason : RejectionReason?

  # 检查所属主题或文档可访问、主题未关闭后，创建根评论。
  def run : Comment?
    unless comment_section.target_visible?
      @rejection_reason = RejectionReason::TargetUnavailable

      return nil
    end

    if CommentSectionQuery.new.id(comment_section.id).belongs_to_closed_topic?
      @rejection_reason = RejectionReason::TopicClosed

      return nil
    end

    CreateComment.create!(
      user_id: user_id,
      comment_section_id: comment_section.id,
      content: content
    )
  end
end
