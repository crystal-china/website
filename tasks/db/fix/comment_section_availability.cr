class Db::Fix::CommentSectionAvailability < LuckyTask::Task
  summary "Rebuild comment section availability (safe to rerun; stop writes first)"

  def call : Nil
    AppDatabase.transaction do
      rebuild_comment_section_availability
    end

    puts "Comment section availability rebuilt"
  end

  # 按所属主题的删除状态、文档是否有正文，重建评论区的公开可访问状态。
  # 只更新 target_available，不改变评论删除状态、计数或编辑时间；运行时应停止并发写入。
  private def rebuild_comment_section_availability : Nil
    # 这里使用了 PostgreSQL 的 UPDATE ... FROM 关联更新, 不属于标准 SQL，是 PostgreSQL 支持的扩展语法；
    # 它不是先执行一次 UPDATE，再执行一次 SELECT，而是一条 SQL。

    # 正常的写法如下：

    # UPDATE comment_sections
    # SET target_available = true
    # WHERE topic_id = 1001;

    # 这里要写入的值已经确定，就是 true。
    # 而我们要根据另一张表的字段计算写入值：

    # UPDATE comment_sections AS section
    # SET target_available = (topic.soft_deleted_at IS NULL)
    # FROM topics AS topic
    # WHERE section.topic_id = topic.id;

    # FROM topics 就是引入提供计算依据的表，WHERE 负责对应两边记录。

    AppDatabase.exec <<-SQL
      UPDATE comment_sections AS thread
      SET target_available = (topic.soft_deleted_at IS NULL)
      FROM topics AS topic
      WHERE thread.topic_id = topic.id
        AND thread.target_available IS DISTINCT FROM (topic.soft_deleted_at IS NULL)
      SQL

    AppDatabase.exec <<-SQL
      UPDATE comment_sections AS thread
      SET target_available = (doc.content IS NOT NULL)
      FROM docs AS doc
      WHERE thread.doc_id = doc.id
        AND thread.target_available IS DISTINCT FROM (doc.content IS NOT NULL)
      SQL
  end
end
