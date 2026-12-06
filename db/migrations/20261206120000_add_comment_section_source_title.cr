class AddCommentSectionSourceTitle::V20261206120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    # 临时用于升级旧数据库；部署后删除，原始 migration 已包含此字段和 trigger。
    alter :comment_sections do
      add source_title : String, default: ""
    end

    execute <<-SQL
      UPDATE comment_sections AS section
      SET source_title = topic.title
      FROM topics AS topic
      WHERE section.topic_id = topic.id
      SQL

    # 文档标题来自导航配置，由 db.sync_doc_content 更新；迁移先用路径兜底。
    execute <<-SQL
      UPDATE comment_sections AS section
      SET source_title = doc.path_index
      FROM docs AS doc
      WHERE section.doc_id = doc.id
      SQL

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

    alter :comment_sections do
      remove :source_title
    end
  end
end
