class AddTopicPinning::V20261128150000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter table_for(Topic) do
      add pinned_at : Time?
    end

    # 独立置顶区只查询置顶主题；普通列表继续使用原有活动时间索引。
    create_index table_for(Topic), :pinned_at, where: Topic::BaseQuery.new.pinned_at.is_not_nil
  end

  def rollback : Nil
    drop_index table_for(Topic), :pinned_at

    alter table_for(Topic) do
      remove :pinned_at
    end
  end
end
