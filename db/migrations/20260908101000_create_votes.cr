class CreateReactions::V20260908101000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :reactions do
      primary_key id : Int64
      add reaction_type : String
      add_belongs_to user : User, on_delete: :cascade
      add_belongs_to comment : Comment?, on_delete: :cascade
      add_belongs_to doc : Doc?, on_delete: :cascade
      add_belongs_to topic : Topic?, on_delete: :cascade
      add_timestamps
    end

    # 表情反馈必须且只能属于一篇文档、一条评论或一篇主题。
    require_nullability_relation(:exactly_one_non_null, :reactions, ["doc_id", "comment_id", "topic_id"])

    # 每个用户针对同一个目标，每种表情类型只能选择一次。
    create_index :reactions, [:reaction_type, :user_id, :comment_id], unique: true
    create_index :reactions, [:reaction_type, :user_id, :doc_id], unique: true
    create_index :reactions, [:reaction_type, :user_id, :topic_id], unique: true
  end

  def rollback : Nil
    drop :reactions
  end
end
