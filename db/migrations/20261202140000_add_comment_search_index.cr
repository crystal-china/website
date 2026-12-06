class AddCommentSearchIndex::V20261202140000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    execute <<-SQL
      CREATE INDEX comments_content_pgroonga_index
      ON comments USING pgroonga (content)
      WHERE soft_deleted_at IS NULL
      SQL
  end

  def rollback : Nil
    execute "DROP INDEX comments_content_pgroonga_index"
  end
end
