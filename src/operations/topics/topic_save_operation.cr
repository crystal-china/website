class Topic::SaveOperation
  include ContentSave

  attribute actor_id : Int64

  before_save prepare_rendered_content

  before_save do
    validate_required actor_id if !new_record? && (title.changed? || content.changed?)

    validate_size_of(
      title,
      max: Topic::MAX_TITLE_LENGTH,
      message: r("validations.topic_title_length").t(
        max: Topic::MAX_TITLE_LENGTH.to_s,
        current: title.value.to_s.size.to_s
      )
    )
  end

  after_save do |topic|
    if new_record?
      ContentRevisions.record(source: topic, editor_id: topic.user_id)
    elsif title.changed? || content.changed?
      ContentRevisions.record(source: topic, editor_id: actor_id.value.not_nil!)
    end

    sync_topic_references(record: topic)
  end

  # 新加 trigger
  # → 标题更新会额外写评论区
  # → 发表评论时，也会写入评论区，两者相反，可能形成死锁。
  # → 在更新主题之前，先锁评论区
  private def update(id) : Topic
    if title.changed?
      # 所有更新，统一方向是：先锁 CommentSection（评论区），  → 再锁 Topic（主题）
      # • 发布顶级评论：先更新评论区楼层，再更新主题回复统计。
      # • 修改主题标题：先用 for_update 锁评论区，再更新主题；trigger 随后更新已锁住的评论区。
      # • 删除／恢复主题：之前也采用先锁评论区、再处理主题的顺序。
      # 总之目的只有一个：
      # 提前按相同顺序拿锁，避免两个事务互相等待；同一事务再次更新自己已锁住的记录，不会被自己的锁阻塞。
      CommentSectionQuery.new.topic_id(id.not_nil!).for_update.first?
    end

    super
  end
end
