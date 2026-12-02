class AddTopicReactionsAndScores::V20261129130000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter :reactions do
      add_belongs_to topic : Topic?, on_delete: :cascade
    end

    drop_nullability_relation(:exactly_one_non_null, :reactions, ["doc_id", "comment_id"])
    require_nullability_relation(:exactly_one_non_null, :reactions, ["doc_id", "comment_id", "topic_id"])
    create_index :reactions, [:reaction_type, :user_id, :topic_id], unique: true

    alter :topics do
      add reaction_counts : JSON::Any, default: JSON.parse({
        "👍" => 0, "👎" => 0, "😄" => 0, "❤️" => 0, "🎉" => 0, "😕" => 0, "👀️" => 0,
      }.to_json)
    end

    # 根据各表情的缓存计数生成净分；新增或修改计数时由数据库自动更新。
    [:comments, :docs, :topics].each do |table|
      execute <<-SQL
        ALTER TABLE #{table}
        ADD score integer GENERATED ALWAYS AS (
          COALESCE((reaction_counts ->> '👍')::integer, 0)
          + COALESCE((reaction_counts ->> '❤️')::integer, 0)
          - COALESCE((reaction_counts ->> '👎')::integer, 0)
        ) STORED NOT NULL
        SQL
    end

    create_index :comments, [:comment_section_id, :score, :id], where_raw: "soft_deleted_at IS NULL"
    create_index :comments, [:root_id, :score, :id], where_raw: "soft_deleted_at IS NULL"
    create_index :topics, [:score, :id], where_raw: "soft_deleted_at IS NULL"
    create_index :docs, [:score, :id]
  end

  def rollback : Nil
    drop_index :docs, [:score, :id]
    drop_index :topics, [:score, :id]
    drop_index :comments, [:root_id, :score, :id]
    drop_index :comments, [:comment_section_id, :score, :id]
    drop_index :reactions, [:reaction_type, :user_id, :topic_id]
    drop_nullability_relation(:exactly_one_non_null, :reactions, ["doc_id", "comment_id", "topic_id"])

    # 旧结构不能保存主题表情；回滚时只移除这类新增记录。
    execute "DELETE FROM reactions WHERE topic_id IS NOT NULL"

    alter :reactions do
      remove_belongs_to :topic
    end

    require_nullability_relation(:exactly_one_non_null, :reactions, ["doc_id", "comment_id"])

    alter :docs do
      remove :score
    end

    alter :comments do
      remove :score
    end

    alter :topics do
      remove :score
      remove :reaction_counts
    end
  end
end
