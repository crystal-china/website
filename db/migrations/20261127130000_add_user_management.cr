class AddUserManagement::V20261127130000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter table_for(User) do
      add role : Int32, default: User::Role::Member.value
      add banned_at : Time?
      add soft_deleted_at : Time?
    end
  end

  def rollback : Nil
    alter table_for(User) do
      remove :soft_deleted_at
      remove :banned_at
      remove :role
    end
  end
end
