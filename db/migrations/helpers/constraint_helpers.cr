module Db::ConstraintHelpers
  # :exactly_one_non_null 要求指定字段必须且只能有一个非空。

  # 允许如下情形
  #
  # left_column | right_column
  # ------------|---------------
  # 有值         | NULL
  # NULL         | 有值

  # 不允许如下情形
  #
  # left_column | right_column
  # ------------|---------------
  # NULL         | NULL
  # 有值         | 有值

  # 例如 doc_id 和 reply_id：评论只能回复文档或另一条评论，不能同时回复两者，也不能两者都不回复。

  # :both_null_or_both_non_null 要求指定字段全部为空或全部非空。

  # 允许如下情形
  #
  # left_column | right_column
  # ------------|---------------
  # NULL         | NULL
  # 有值         | 有值

  # 不允许如下情形
  #
  # left_column | right_column
  # ------------|---------------
  # 有值         | NULL
  # NULL         | 有值

  # 例如 reply_id 和 root_reply_id：顶级评论两者都为空，子评论则必须同时记录父评论和根评论。

  # :at_least_one_non_null 要求至少一个字段非空，也允许多个字段都有值。
  # 例如通知：主题通知只有 topic_id，文档评论只有 comment_id，主题评论两者都有。
  def require_nullability_relation(
    relation : Symbol,
    table_name : Symbol,
    columns : Array(String),
  ) : Nil
    # num_nonnulls 是 PostgreSQL 内置函数，计算当前这一行的参数中，有几个不是 NULL。
    non_null_count = "num_nonnulls(#{columns.join(", ")})"
    condition = case relation
                when :exactly_one_non_null
                  # 只有一个非空
                  "#{non_null_count} = 1"
                when :both_null_or_both_non_null
                  # 非空数量要么 0, 要么所有
                  "#{non_null_count} IN (0, #{columns.size})"
                when :at_least_one_non_null
                  # 至少一个
                  "#{non_null_count} >= 1"
                else
                  raise ArgumentError.new("Unsupported nullability relation: #{relation}")
                end

    execute <<-SQL
      ALTER TABLE #{table_name}
      ADD CONSTRAINT "#{table_name}_#{columns.join("_")}_check"
      CHECK (#{condition})
      SQL
  end

  def drop_nullability_relation(
    relation : Symbol,
    table_name : Symbol,
    columns : Array(String),
  ) : Nil
    execute <<-SQL
      ALTER TABLE #{table_name}
      DROP CONSTRAINT IF EXISTS "#{table_name}_#{columns.join("_")}_check"
      SQL
  end

  # 两列非空时不能相等：例如 (3, 4) 允许，(3, 3) 拒绝。
  # 不限制 NULL；要求非空时，仍需在字段上定义 NOT NULL。
  def require_different_values(
    table_name : Symbol,
    left_column : String,
    right_column : String,
  ) : Nil
    execute <<-SQL
      ALTER TABLE #{table_name}
      ADD CONSTRAINT "#{table_name}_#{left_column}_#{right_column}_different_check"
      CHECK ("#{left_column}" <> "#{right_column}")
      SQL
  end

  def drop_different_values(
    table_name : Symbol,
    left_column : String,
    right_column : String,
  ) : Nil
    execute <<-SQL
      ALTER TABLE #{table_name}
      DROP CONSTRAINT IF EXISTS "#{table_name}_#{left_column}_#{right_column}_different_check"
      SQL
  end
end

class Avram::Migrator::Migration::V1
  include Db::ConstraintHelpers
end
