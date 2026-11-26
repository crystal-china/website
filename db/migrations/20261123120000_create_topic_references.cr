class CreateTopicReferences::V20261123120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create table_for(TopicReference) do
      primary_key id : Int64
      add_belongs_to topic : Topic, on_delete: :cascade
      add_belongs_to source_topic : Topic?, on_delete: :cascade
      add_belongs_to source_comment : Comment?, on_delete: :cascade
      add_timestamps
    end

    require_nullability_relation(
      :exactly_one_non_null,
      table_name: "topic_references",
      left_column: "source_topic_id",
      right_column: "source_comment_id"
    )
    require_different_values("topic_references", "topic_id", "source_topic_id")

    create_index(
      table_for(TopicReference),
      [:topic_id, :source_topic_id],
      unique: true,
      where_raw: "source_topic_id IS NOT NULL"
    )
    create_index(
      table_for(TopicReference),
      [:topic_id, :source_comment_id],
      unique: true,
      where_raw: "source_comment_id IS NOT NULL"
    )
  end

  def rollback : Nil
    drop table_for(TopicReference)
  end
end
