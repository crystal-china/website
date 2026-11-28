module Db::CommentSectionHelpers
  # 按所属主题的删除状态、文档是否有正文，重建评论区的公开可访问状态。
  # 只更新 target_available，不改变评论删除状态、计数或编辑时间；运行时应停止并发写入。
  def rebuild_comment_section_availability : Nil
    execute <<-SQL
      UPDATE comment_sections AS thread
      SET target_available = (topic.soft_deleted_at IS NULL)
      FROM topics AS topic
      WHERE thread.topic_id = topic.id
        AND thread.target_available IS DISTINCT FROM (topic.soft_deleted_at IS NULL)
      SQL

    execute <<-SQL
      UPDATE comment_sections AS thread
      SET target_available = (doc.content IS NOT NULL)
      FROM docs AS doc
      WHERE thread.doc_id = doc.id
        AND thread.target_available IS DISTINCT FROM (doc.content IS NOT NULL)
      SQL
  end
end

class Avram::Migrator::Migration::V1
  include Db::CommentSectionHelpers
end
