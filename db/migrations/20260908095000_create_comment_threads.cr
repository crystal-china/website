class CreateCommentSections::V20260908095000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    # 保留历史表名，后续 RenameCommentThreadsToCommentSections 统一处理已有库和空库。
    create :comment_threads do
      primary_key id : Int64
      add_belongs_to doc : Doc?, on_delete: :cascade, unique: true
      add_belongs_to topic : Topic?, on_delete: :cascade, unique: true
      # 所属主题或文档是否允许公开访问；创建时由应用赋值，后续由 trigger 同步。
      add target_available : Bool, default: false

      # 当前评论区已分配的最大顶级楼层。
      # 新增顶级评论时，assign_comment_floor trigger 原子自增它，并将新值写入 comments.floor。
      add floor_counter : Int32, default: 0
      # 未软删除的根评论数量，用于主评论区分页；撤回仍参与计数。
      add root_comments_count : Int32, default: 0
      add_timestamps
    end

    require_nullability_relation(:exactly_one_non_null, "comment_threads", "doc_id", "topic_id")
    create_topic_sync_trigger
    create_doc_sync_trigger
  end

  def rollback : Nil
    drop_trigger table_for(Doc), "sync_doc_comment_thread_availability_after_update"
    drop_function "sync_doc_comment_thread_availability"
    drop_trigger table_for(Topic), "sync_topic_comment_thread_availability_after_update"
    drop_function "sync_topic_comment_thread_availability"

    drop :comment_threads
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
