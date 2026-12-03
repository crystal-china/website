class CreateContentRevisions::V20261202120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :content_revisions do
      primary_key id : Int64
      add_belongs_to topic : Topic?, on_delete: :cascade, index: false
      add_belongs_to comment : Comment?, on_delete: :cascade, index: false
      add_belongs_to editor : User?, on_delete: :nullify, index: false
      add title : String?
      add content : String
      add_timestamps
    end

    require_nullability_relation(:exactly_one_non_null, :content_revisions, ["topic_id", "comment_id"])
    create_index :content_revisions, [:topic_id, :id], where_raw: "topic_id IS NOT NULL"
    create_index :content_revisions, [:comment_id, :id], where_raw: "comment_id IS NOT NULL"
  end

  def rollback : Nil
    drop :content_revisions
  end
end
