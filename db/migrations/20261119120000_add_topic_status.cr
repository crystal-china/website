class AddTopicStatus::V20261119120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter table_for(Topic) do
      add closed_at : Time?
      add_belongs_to closed_by : User?, on_delete: :nullify, index: false
    end
  end

  def rollback : Nil
    alter table_for(Topic) do
      remove :closed_by_id
      remove :closed_at
    end
  end
end
