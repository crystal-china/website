require "../spec_helper"
require "../../tasks/db/sync_doc_content"

describe "Comment section source titles" do
  it "caches new topic titles, follows database title updates and rolls back with them" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Titles", slug: "source-titles", summary: "Test", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Original title", content: "Body")
    section = CommentSectionQuery.new.topic_id(topic.id).first

    section.source_title.should eq("Original title")
    AppDatabase.exec "UPDATE topics SET title = $1 WHERE id = $2", "Updated title", topic.id
    section.reload.source_title.should eq("Updated title")
    section.reload.updated_at.should eq(section.updated_at)

    AppDatabase.transaction do
      AppDatabase.exec "UPDATE topics SET title = $1 WHERE id = $2", "Rolled back title", topic.id
      section.reload.source_title.should eq("Rolled back title")
      AppDatabase.rollback
    end

    section.reload.source_title.should eq("Updated title")
  end

  it "locks the comment section before updating a topic title" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Title locks", slug: "source-title-locks", summary: "Test", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Original title", content: "Body")
    query_count = Avram::Events::QueryEvent.logged_events.size

    UpdateTopic.update!(topic, title: "Edited title", actor_id: author.id)

    queries = Avram::Events::QueryEvent.logged_events.skip(query_count).map(&.query)
    section_lock = queries.index { |sql| sql.includes?("FROM comment_sections") && sql.includes?("FOR UPDATE") }.not_nil!
    topic_update = queries.index(&.starts_with?("UPDATE topics")).not_nil!

    section_lock.should be < topic_update
    CommentSectionQuery.new.topic_id(topic.id).first.source_title.should eq("Edited title")
  end

  it "uses navigation titles or paths and refreshes the cache even when document content is unchanged" do
    Dir.cd(File.expand_path("../fixtures/doc_navigation", __DIR__)) do
      DocNavigation.load
      doc = DocContent.sync("/docs/chapter", File.read("public/markdowns/chapter.md"))
      section = CommentSectionQuery.new.doc_id(doc.id).first
      section.source_title.should eq("第二篇文档")

      standalone = SaveDoc.create!(path_index: "/docs/standalone", content: "Body")
      CommentSectionQuery.new.doc_id(standalone.id).first.source_title.should eq("/docs/standalone")

      section = SaveCommentSection.update!(section, source_title: "Outdated navigation title")
      Db::SyncDocContent.new.call

      section.reload.source_title.should eq("第二篇文档")
      section.reload.updated_at.should eq(section.updated_at)
      doc.reload.content_updated_at.should eq(doc.content_updated_at)
      doc.reload.updated_at.should eq(doc.updated_at)
    end
  ensure
    DocNavigation.load
  end

  it "backfills existing sections and removes its column, function and trigger on rollback" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA comment_section_source_title_spec"
      AppDatabase.exec "SET LOCAL search_path TO comment_section_source_title_spec"
      AppDatabase.exec "CREATE TABLE topics (id bigint PRIMARY KEY, title text NOT NULL)"
      AppDatabase.exec "CREATE TABLE docs (id bigint PRIMARY KEY, path_index text NOT NULL)"
      AppDatabase.exec "CREATE TABLE comment_sections (id bigint PRIMARY KEY, topic_id bigint, doc_id bigint)"
      AppDatabase.exec "INSERT INTO topics VALUES (1, 'Existing topic')"
      AppDatabase.exec "INSERT INTO docs VALUES (2, '/docs/existing')"
      AppDatabase.exec "INSERT INTO comment_sections VALUES (1, 1, NULL), (2, NULL, 2)"
      migration = AddCommentSectionSourceTitle::V20261206120000.new

      migration.migrate
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.query_all("SELECT source_title FROM comment_sections ORDER BY id", as: String).should eq(["Existing topic", "/docs/existing"])
      AppDatabase.exec "UPDATE topics SET title = 'Renamed topic' WHERE id = 1"
      AppDatabase.query_one("SELECT source_title FROM comment_sections WHERE id = 1", as: String).should eq("Renamed topic")

      migration.reset_prepared_statements
      migration.rollback
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.query_one("SELECT count(*) FROM information_schema.columns WHERE table_schema = 'comment_section_source_title_spec' AND table_name = 'comment_sections' AND column_name = 'source_title'", as: Int64).should eq(0)
      AppDatabase.query_one("SELECT count(*) FROM pg_proc WHERE pronamespace = 'comment_section_source_title_spec'::regnamespace", as: Int64).should eq(0)
      AppDatabase.query_one("SELECT count(*) FROM pg_trigger WHERE tgrelid = 'topics'::regclass AND NOT tgisinternal", as: Int64).should eq(0)

      AppDatabase.rollback
    end
  end
end
