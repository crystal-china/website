module ContentRevisions
  # 同一内容两次快照至少间隔十五分钟，不随中间的编辑延长。
  SNAPSHOT_INTERVAL = 15.minutes

  # 保存主题标题和正文或评论正文，供创建和编辑时记录版本。
  def self.record(*, source : Topic | Comment, editor_id : Int64) : Nil
    return if ContentRevisionQuery.new.for_source(source).created_at.gt(Time.utc - SNAPSHOT_INTERVAL).any?

    SaveContentRevision.create!(
      topic_id: source.is_a?(Topic) ? source.id : nil,
      comment_id: source.is_a?(Comment) ? source.id : nil,
      editor_id: editor_id,
      title: source.is_a?(Topic) ? source.title : nil,
      content: source.content
    )
  end
end
