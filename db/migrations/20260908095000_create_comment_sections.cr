class CreateCommentSections::V20260908095000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :comment_sections do
      primary_key id : Int64
      add_belongs_to doc : Doc?, on_delete: :cascade, unique: true
      add_belongs_to topic : Topic?, on_delete: :cascade, unique: true
      # 搜索结果的来源标题；文档标题由导航同步任务维护。
      add source_title : String, default: ""
      # 所属主题或文档是否允许公开访问；创建时由应用赋值，后续由 trigger 同步。
      add target_available : Bool, default: false

      # 当前评论区已分配的最大顶级楼层。
      # 新增顶级评论时，assign_comment_floor trigger 原子自增它，并将新值写入 comments.floor。
      add floor_counter : Int32, default: 0
      # 未软删除的根评论数量，用于主评论区分页；撤回仍参与计数。
      add root_comments_count : Int32, default: 0
      add_timestamps
    end

    require_nullability_relation(:exactly_one_non_null, :comment_sections, ["doc_id", "topic_id"])
    # 主题删除或恢复时，只同步其评论区，不改动评论本身的删除状态。
    add_column_sync(
      source_table: :topics,
      source_column: :soft_deleted_at,
      target_table: :comment_sections,
      target_column: :target_available,
      source_condition: "IS NULL"
    )

    # 文档来源消失或重新出现时同步评论区；空字符串仍是有效正文。
    add_column_sync(
      source_table: :docs,
      source_column: :content,
      target_table: :comment_sections,
      target_column: :target_available,
      source_condition: "IS NOT NULL"
    )

    add_column_sync(
      source_table: :topics,
      source_column: :title,
      target_table: :comment_sections,
      target_column: :source_title
    )
  end

  def rollback : Nil
    remove_column_sync(
      source_table: :topics,
      target_table: :comment_sections,
      target_column: :source_title
    )
    remove_column_sync(
      source_table: :docs,
      target_table: :comment_sections,
      target_column: :target_available
    )
    remove_column_sync(
      source_table: :topics,
      target_table: :comment_sections,
      target_column: :target_available
    )

    drop :comment_sections
  end
end
