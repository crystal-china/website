class Comment::SaveOperation
  include ContentSave

  # 仅用于本次操作，不写入 Comment；管理员编辑时不能把作者误记为操作者。
  attribute actor_id : Int64

  # 转换 HTML, 同时处理 @user, #123 以及 info block, 保存到 content_html 字段作为缓存。
  before_save prepare_rendered_content

  before_save do
    validate_required actor_id if !new_record? && content.changed?
  end

  # 保存后统一准备评论区，再依次同步引用、更新统计和执行新建／编辑业务。
  after_save do |comment|
    if new_record?
      ContentRevisions.record(source: comment, editor_id: comment.user_id)
    elsif content.changed?
      ContentRevisions.record(source: comment, editor_id: actor_id.value.not_nil!)
    end

    if content.changed? || soft_deleted_at.changed?
      # preload_comment_section(comment), Avram 提供的给已有对象补充预加载的类方法
      comment = CommentQuery.preload_comment_section(comment, &.preload_doc.preload_topic)
    end

    # 更新引用关系，并返回要发送同志的 topics 列表。
    sync_topic_references(record: comment)

    # 更新所属主题的评论数量，最后回复用户，最后活跃时间。
    refresh_topic_activity(comment: comment)

    # 正文变化时发送新增或编辑通知
    send_content_notifications(
      comment: comment,
      actor_id: actor_id.value || comment.user_id
    )

    # 如果是新建评论，直接更新作者的已读位置。
    if new_record? && (topic_id = comment.comment_section.topic_id)
      TopicReading.mark_as_read(
        topic_id: topic_id,
        user_id: comment.user_id,
        last_reply_id: comment.id
      )
    end

    self.record = comment
  end

  # 主题统计：新增由数据库 trigger 递增；软删除和 restore 在此重算。
  # 正文编辑和表情反馈不重算统计。
  private def refresh_topic_activity(*, comment : Comment) : Nil
    if !new_record? && soft_deleted_at.changed?
      TopicActivity.refresh comment.comment_section
    end
  end

  # 创建时，不允许同时指定父评论和评论区，评论区会自动从父评论取得。
  private def validate_comment_target : Nil
    if parent_id.value && comment_section_id.value
      add_error :comment_section_id_or_parent_id, r("validations.comment_target_conflict").t
    end
  end

  # 初始化新评论的表情反馈数据。
  private def initialize_reaction_counts : Nil
    reaction_counts.value = Comment::ReactionCounts.from_json(
      {
        👍:  0,
        👎:  0,
        😄:  0,
        ❤️: 0,
        🎉:  0,
        😕:  0,
        👀️: 0,
      }.to_json
    )
  end
end
