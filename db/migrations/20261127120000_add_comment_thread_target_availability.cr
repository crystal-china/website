class AddCommentThreadTargetAvailability::V20261127120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter table_for(CommentThread) do
      add target_available : Bool, default: false
    end

    create_topic_sync_trigger
    create_doc_sync_trigger
    rebuild_comment_thread_availability
  end

  def rollback : Nil
    drop_trigger table_for(Doc), "sync_doc_comment_thread_availability_after_update"
    drop_function "sync_doc_comment_thread_availability"
    drop_trigger table_for(Topic), "sync_topic_comment_thread_availability_after_update"
    drop_function "sync_topic_comment_thread_availability"

    alter table_for(CommentThread) do
      remove :target_available
    end
  end

  # 主题删除或恢复时，只同步其评论区，不改动评论本身的删除状态。
  private def create_topic_sync_trigger : Nil
    create_function(
      "sync_topic_comment_thread_availability",
      comment_thread_availability_sync_sql(
        foreign_key: "topic_id",
        availability_condition: "soft_deleted_at IS NULL"
      )
    )

    create_trigger(
      table_for(Topic),
      "sync_topic_comment_thread_availability_after_update",
      "sync_topic_comment_thread_availability",
      callback: :after
    )
  end

  # 文档来源消失或重新出现时同步评论区；空字符串仍是有效正文。
  private def create_doc_sync_trigger : Nil
    create_function(
      "sync_doc_comment_thread_availability",
      comment_thread_availability_sync_sql(
        foreign_key: "doc_id",
        availability_condition: "content IS NOT NULL"
      )
    )

    create_trigger(
      table_for(Doc),
      "sync_doc_comment_thread_availability_after_update",
      "sync_doc_comment_thread_availability",
      callback: :after
    )
  end

  # 生成来源状态变化时，同步评论区可访问状态的 trigger 函数体。
  private def comment_thread_availability_sync_sql(
    *,
    foreign_key : String,
    availability_condition : String,
  ) : String
    <<-SQL
      BEGIN
        IF (OLD.#{availability_condition}) <> (NEW.#{availability_condition}) THEN
          UPDATE comment_threads
          SET target_available = (NEW.#{availability_condition})
          WHERE #{foreign_key} = NEW.id;
        END IF;

        RETURN NULL;
      END;
      SQL
  end
end
