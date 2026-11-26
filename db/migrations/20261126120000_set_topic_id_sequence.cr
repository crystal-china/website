class SetTopicIdSequence::V20261126120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    execute "ALTER SEQUENCE topics_id_seq START WITH 1000 RESTART WITH 1000"
  end

  def rollback : Nil
    # 恢复序列的初始起点，当前已分配的编号继续递增。
    execute "ALTER SEQUENCE topics_id_seq START WITH 1"
  end
end
