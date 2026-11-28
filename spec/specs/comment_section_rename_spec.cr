require "../spec_helper"

private def comment_section_database_objects : Array(String)
  AppDatabase.query_all(
    <<-SQL, as: String
      SELECT 'relation:' || relname FROM pg_class
      WHERE relnamespace = current_schema()::regnamespace
      UNION ALL
      SELECT 'constraint:' || conname FROM pg_constraint
      WHERE connamespace = current_schema()::regnamespace
      UNION ALL
      SELECT 'trigger:' || tgname FROM pg_trigger
      JOIN pg_class ON pg_class.oid = tgrelid
      WHERE relnamespace = current_schema()::regnamespace AND NOT tgisinternal
      UNION ALL
      SELECT 'function:' || pg_get_functiondef(oid) FROM pg_proc
      WHERE pronamespace = current_schema()::regnamespace AND prokind = 'f'
      ORDER BY 1
      SQL
  )
end

describe RenameCommentThreadsToCommentSections::V20261128120000 do
  it "renames the historical schema and rolls back without losing data or database objects" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA comment_section_rename_spec"
      AppDatabase.exec "SET LOCAL search_path TO comment_section_rename_spec"
      AppDatabase.exec "CREATE TABLE users (id bigint PRIMARY KEY)"
      AppDatabase.exec <<-SQL
        CREATE TABLE topics (
          id bigint PRIMARY KEY,
          soft_deleted_at timestamptz,
          replies_count integer NOT NULL DEFAULT 0,
          last_reply_id bigint,
          last_reply_user_id bigint,
          last_active_at timestamptz
        )
        SQL
      AppDatabase.exec "CREATE TABLE docs (id bigint PRIMARY KEY, content text)"

      {CreateCommentSections::V20260908095000.new, CreateComments::V20260908100000.new}.each do |migration|
        migration.migrate
        migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      end

      AppDatabase.exec "INSERT INTO users VALUES (1)"
      AppDatabase.exec "INSERT INTO topics (id) VALUES (1)"
      AppDatabase.exec "INSERT INTO docs VALUES (1, 'document')"
      AppDatabase.exec "INSERT INTO comment_threads (topic_id, target_available) VALUES (1, true)"
      AppDatabase.exec "INSERT INTO comment_threads (doc_id, target_available) VALUES (1, true)"
      AppDatabase.exec <<-SQL
        INSERT INTO comments (id, comment_thread_id, user_id, content, vote_counts)
        VALUES (10, 1, 1, 'topic comment', '{}'), (11, 2, 1, 'document comment', '{}')
        SQL
      AppDatabase.exec "CREATE TABLE votes (id bigint PRIMARY KEY, comment_id bigint REFERENCES comments(id))"
      AppDatabase.exec "INSERT INTO votes VALUES (1, 10), (2, 11)"

      objects = comment_section_database_objects
      sections = AppDatabase.query_all("SELECT row_to_json(section)::text FROM comment_threads AS section ORDER BY id", as: String)
      comments = AppDatabase.query_all("SELECT row_to_json(comment)::text FROM comments AS comment ORDER BY id", as: String)
      sequence = AppDatabase.query_one("SELECT last_value, is_called FROM comment_threads_id_seq", as: {Int64, Bool})
      migration = RenameCommentThreadsToCommentSections::V20261128120000.new

      migration.migrate
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      comment_section_database_objects.any?(&.includes?("comment_thread")).should be_false
      AppDatabase.query_all("SELECT row_to_json(section)::text FROM comment_sections AS section ORDER BY id", as: String).should eq(sections)
      AppDatabase.query_all("SELECT row_to_json(comment)::text FROM comments AS comment ORDER BY id", as: String).should eq(comments.map(&.gsub("comment_thread_id", "comment_section_id")))
      AppDatabase.query_one("SELECT last_value, is_called FROM comment_sections_id_seq", as: {Int64, Bool}).should eq(sequence)
      AppDatabase.query_all("SELECT comment_id FROM votes ORDER BY id", as: Int64).should eq([10_i64, 11_i64])

      AppDatabase.exec "UPDATE topics SET soft_deleted_at = now() WHERE id = 1"
      AppDatabase.exec "UPDATE docs SET content = NULL WHERE id = 1"

      AppDatabase.query_all("SELECT target_available FROM comment_sections ORDER BY id", as: Bool).should eq([false, false])

      AppDatabase.exec "UPDATE topics SET soft_deleted_at = NULL WHERE id = 1"
      AppDatabase.exec "UPDATE docs SET content = '' WHERE id = 1"
      AppDatabase.exec "UPDATE comments SET soft_deleted_at = now() WHERE id = 10"

      AppDatabase.query_all("SELECT root_comments_count FROM comment_sections ORDER BY id", as: Int32).should eq([0, 1])

      AppDatabase.exec "UPDATE comments SET soft_deleted_at = NULL WHERE id = 10"
      AppDatabase.exec <<-SQL
        INSERT INTO comments (id, comment_section_id, user_id, content, vote_counts)
        VALUES (12, 1, 1, 'new reply', '{}')
        SQL

      AppDatabase.query_one("SELECT floor FROM comments WHERE id = 12", as: Int32).should eq(2)
      AppDatabase.query_one("SELECT replies_count FROM topics WHERE id = 1", as: Int32).should eq(2)

      migration.reset_prepared_statements
      migration.rollback
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      comment_section_database_objects.should eq(objects)
      AppDatabase.query_one("SELECT comment_thread_id FROM comments WHERE id = 12", as: Int64).should eq(1)
      AppDatabase.query_one("SELECT last_value, is_called FROM comment_threads_id_seq", as: {Int64, Bool}).should eq(sequence)
      AppDatabase.exec "UPDATE comments SET soft_deleted_at = now() WHERE id = 12"

      AppDatabase.query_all("SELECT root_comments_count FROM comment_threads ORDER BY id", as: Int32).should eq([1, 1])

      AppDatabase.rollback
    end
  end
end
