require "../spec_helper"

describe Db::ConstraintHelpers do
  it "checks all eight null combinations for three target columns" do
    migration = CreateComments::V20260908100000.new
    expectations = {
      :exactly_one_non_null       => [false, true, true, true, false, false, false, false],
      :both_null_or_both_non_null => [true, false, false, false, false, false, false, true],
      :at_least_one_non_null      => [false, true, true, true, true, true, true, true],
    }

    expectations.each do |relation, expected|
      migration.reset_prepared_statements
      migration.require_nullability_relation(relation, :reactions, ["doc_id", "comment_id", "topic_id"])
      statement = migration.prepared_statements.first
      condition = statement.match!(/CHECK \((.+)\)/)[1]
      sql = <<-SQL
        SELECT #{condition}
        FROM (VALUES
          (NULL::bigint, NULL::bigint, NULL::bigint),
          (1, NULL, NULL),
          (NULL, 2, NULL),
          (NULL, NULL, 3),
          (1, 2, NULL),
          (1, NULL, 3),
          (NULL, 2, 3),
          (1, 2, 3)
        ) AS targets(doc_id, comment_id, topic_id)
        SQL

      AppDatabase.query_all(sql, as: Bool).should eq(expected)
      statement.should contain("reactions_doc_id_comment_id_topic_id_check")

      migration.reset_prepared_statements
      migration.drop_nullability_relation(relation, :reactions, ["doc_id", "comment_id", "topic_id"])
      migration.prepared_statements.first.should contain("reactions_doc_id_comment_id_topic_id_check")
    end
  end

  it "checks all four null combinations for each supported relation" do
    migration = CreateComments::V20260908100000.new
    expectations = {
      :exactly_one_non_null       => [false, true, true, false],
      :both_null_or_both_non_null => [true, false, false, true],
      :at_least_one_non_null      => [false, true, true, true],
    }

    expectations.each do |relation, expected|
      migration.reset_prepared_statements
      migration.require_nullability_relation(relation, :notifications, ["topic_id", "comment_id"])
      statement = migration.prepared_statements.first
      condition = statement.match!(/CHECK \((.+)\)/)[1]
      sql = <<-SQL
        SELECT #{condition}
        FROM (VALUES
          (NULL::bigint, NULL::bigint),
          (1, NULL),
          (NULL, 2),
          (1, 2)
        ) AS targets(topic_id, comment_id)
        SQL
      actual = AppDatabase.query_all(sql, as: Bool)

      actual.should eq(expected)
    end
  end
end
