class CreateDocs::V20250309141337 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :docs do
      primary_key id : Int64
      add path_index : String, unique: true, index: true
      add view_count : Int32, default: 0
      add reaction_counts : JSON::Any, default: JSON.parse({"❤️" => 0, "👍" => 0, "👎" => 0}.to_json)
      # Raw Markdown used by PGroonga document search.
      add content : String?
      # Stable content identity; unlike file mtime, Git checkout does not change it.
      add content_digest : String?
      # Changes only when the Markdown content digest changes.
      add content_updated_at : Time?
      add_timestamps
    end

    # 根据各表情的缓存计数生成净分，计数变化时由数据库自动更新。
    execute <<-SQL
      ALTER TABLE docs
      ADD score integer GENERATED ALWAYS AS (
        COALESCE((reaction_counts ->> '👍')::integer, 0)
        + COALESCE((reaction_counts ->> '❤️')::integer, 0)
        - COALESCE((reaction_counts ->> '👎')::integer, 0)
      ) STORED NOT NULL
      SQL

    execute "CREATE INDEX docs_content_pgroonga_index ON docs USING pgroonga (content)"
  end

  def rollback : Nil
    drop :docs
  end
end
