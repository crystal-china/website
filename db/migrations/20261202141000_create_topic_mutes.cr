class CreateTopicMutes::V20261202141000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :topic_mutes do
      primary_key id : Int64
      add_belongs_to topic : Topic, on_delete: :cascade, index: false
      add_belongs_to user : User, on_delete: :cascade
      add_timestamps
    end

    create_index :topic_mutes, [:topic_id, :user_id], unique: true
  end

  def rollback : Nil
    drop :topic_mutes
  end
end
