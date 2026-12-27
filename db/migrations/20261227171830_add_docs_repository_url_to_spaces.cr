class AddDocsRepositoryUrlToSpaces::V20261227171830 < Avram::Migrator::Migration::V1
  def migrate : Nil
    alter :spaces do
      add docs_repository_url : String?
    end
  end

  def rollback : Nil
    alter :spaces do
      remove :docs_repository_url
    end
  end
end
