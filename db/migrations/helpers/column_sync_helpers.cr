module Db::ColumnSyncHelpers
  # 来源字段变化时，将新值复制到 target_foreign_key 指向该记录的全部目标行。
  # 仅同步后续更新，不初始化或回填数据，也不修改目标行的 updated_at。
  # 外键默认使用来源表名单数加 _id，例如 topics 对应 topic_id；来源主键默认为 id。
  # source_condition 追加在来源字段后，如 IS NULL；指定后比较并同步判断结果，而非原始字段值。
  def add_column_sync(
    *,
    source_table : Symbol,
    source_column : Symbol,
    target_table : Symbol,
    target_column : Symbol,
    source_condition : String = "",
    target_foreign_key : Symbol | String = "#{Wordsmith::Inflector.singularize(source_table.to_s)}_id",
    source_primary_key : Symbol = :id,
  ) : Nil
    name = "sync_#{source_table}_#{target_table}_#{target_column}"
    old_value = %(OLD."#{source_column}" #{source_condition}).strip
    new_value = %(NEW."#{source_column}" #{source_condition}).strip

    # 这个函数实际被谁调用，取决于后面的 trigger 中的  AFTER UPDATE ON ???
    # 在这里是 source_table
    create_function name, <<-SQL
      BEGIN
        IF (#{old_value}) IS DISTINCT FROM (#{new_value}) THEN
          UPDATE "#{target_table}"
          SET "#{target_column}" = (#{new_value})
          WHERE "#{target_foreign_key}" = NEW."#{source_primary_key}"
            AND "#{target_column}" IS DISTINCT FROM (#{new_value});
        END IF;

        RETURN NULL;
      END;
      SQL

    create_trigger(
      source_table,
      "#{name}_after_update",
      name,
      callback: :after
    )
  end

  def remove_column_sync(
    *,
    source_table : Symbol,
    target_table : Symbol,
    target_column : Symbol,
  ) : Nil
    name = "sync_#{source_table}_#{target_table}_#{target_column}"

    drop_trigger source_table, "#{name}_after_update"
    drop_function name
  end
end

class Avram::Migrator::Migration::V1
  include Db::ColumnSyncHelpers
end
