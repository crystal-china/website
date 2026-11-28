# 将评论区及其数据库对象统一改名，保留所有记录、ID、计数和关联。
# 执行时应停止旧版应用，完成迁移后再启动使用 CommentSection 的新版应用。
class RenameCommentThreadsToCommentSections::V20261128120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    rename_comment_section_objects(from_name: "comment_thread", to_name: "comment_section")
  end

  def rollback : Nil
    rename_comment_section_objects(from_name: "comment_section", to_name: "comment_thread")
  end

  private def rename_comment_section_objects(*, from_name : String, to_name : String) : Nil
    execute "ALTER TABLE #{from_name}s RENAME TO #{to_name}s"
    execute "ALTER TABLE comments RENAME COLUMN #{from_name}_id TO #{to_name}_id"
    execute "ALTER SEQUENCE #{from_name}s_id_seq RENAME TO #{to_name}s_id_seq"

    rename_constraints_and_indexes(from_name: from_name, to_name: to_name)
    update_and_rename_functions(from_name: from_name, to_name: to_name)
    rename_triggers(from_name: from_name, to_name: to_name)
  end

  # 更新外键、主键、CHECK、NOT NULL 约束的名称，再更新剩余索引名称。
  private def rename_constraints_and_indexes(*, from_name : String, to_name : String) : Nil
    execute <<-SQL
      DO $rename_comment_section_constraints$
      DECLARE
        item record;
      BEGIN
        FOR item IN
          SELECT conrelid::regclass AS table_name, conname
          FROM pg_constraint
          WHERE conrelid IN ('comments'::regclass, '#{to_name}s'::regclass)
            AND strpos(conname, '#{from_name}') > 0
        LOOP
          EXECUTE format('ALTER TABLE %s RENAME CONSTRAINT %I TO %I',
            item.table_name, item.conname, replace(item.conname, '#{from_name}', '#{to_name}'));
        END LOOP;

        FOR item IN
          SELECT indexrelid::regclass AS index_name, index_class.relname
          FROM pg_index
          JOIN pg_class AS index_class ON index_class.oid = indexrelid
          WHERE indrelid IN ('comments'::regclass, '#{to_name}s'::regclass)
            AND strpos(index_class.relname, '#{from_name}') > 0
        LOOP
          EXECUTE format('ALTER INDEX %s RENAME TO %I',
            item.index_name, replace(item.relname, '#{from_name}', '#{to_name}'));
        END LOOP;
      END;
      $rename_comment_section_constraints$;
      SQL
  end

  # 保留现有函数逻辑，只替换函数体内的表名、外键列名及函数自身的旧名称。
  private def update_and_rename_functions(*, from_name : String, to_name : String) : Nil
    execute <<-SQL
      DO $rename_comment_section_functions$
      DECLARE
        item record;
      BEGIN
        FOR item IN
          SELECT oid::regprocedure AS signature, proname, prosrc,
                 pg_get_functiondef(oid) AS definition
          FROM pg_proc
          WHERE pronamespace = current_schema()::regnamespace AND prokind = 'f'
            AND (strpos(proname, '#{from_name}') > 0 OR strpos(prosrc, '#{from_name}') > 0)
        LOOP
          EXECUTE replace(item.definition, item.prosrc,
            replace(item.prosrc, '#{from_name}', '#{to_name}'));

          IF strpos(item.proname, '#{from_name}') > 0 THEN
            EXECUTE format('ALTER FUNCTION %s RENAME TO %I',
              item.signature, replace(item.proname, '#{from_name}', '#{to_name}'));
          END IF;
        END LOOP;
      END;
      $rename_comment_section_functions$;
      SQL
  end

  # 使用完整名称重命名计数 trigger，让 PostgreSQL 按相同规则截断长名称。
  private def rename_triggers(*, from_name : String, to_name : String) : Nil
    {"increment", "decrement", "soft_delete", "restore"}.each do |event|
      execute <<-SQL
        ALTER TRIGGER trigger_#{event}_comments_#{from_name}s_root_comments_count ON comments
        RENAME TO trigger_#{event}_comments_#{to_name}s_root_comments_count
        SQL
    end

    {"docs" => "doc", "topics" => "topic"}.each do |table_name, target|
      execute <<-SQL
        ALTER TRIGGER sync_#{target}_#{from_name}_availability_after_update ON #{table_name}
        RENAME TO sync_#{target}_#{to_name}_availability_after_update
        SQL
    end
  end
end
