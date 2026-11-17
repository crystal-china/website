class AddTopicViewCount::V20261117120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter table_for(Topic) do
      add view_count : Int32, default: 0
    end
  end

  def rollback : Nil
    alter table_for(Topic) do
      remove :view_count
    end
  end
end
