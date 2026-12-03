require "../spec_helper"

describe "Reaction schema" do
  it "initializes topic reactions and scores for every content type" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Reaction schema", slug: "reaction-schema", summary: "Reactions", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Topic reactions", content: "Body")
    doc = SaveDoc.create!(path_index: "/docs/reaction-schema", content: "Body")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Comment")
    reply = ReplyToComment.create!(user_id: author.id, parent_id: comment.id, content: "Reply")
    counts = Hash(String, Int32).from_json(topic.reaction_counts.to_json)

    counts.keys.should eq(["❤️", "👍", "👎", "😄", "😕", "👀️", "🎉"])
    counts.values.should eq(Array.new(7, 0))
    [comment, reply].each do |record|
      comment_counts = Hash(String, Int32).from_json(record.reaction_counts.to_json)
      comment_counts.keys.should eq(counts.keys)
      comment_counts.values.should eq(Array.new(7, 0))
      record.score.should eq(0)
    end
    doc_counts = Hash(String, Int32).from_json(doc.reaction_counts.to_json)
    doc_counts.keys.should eq(["❤️", "👍", "👎"])
    doc_counts.values.should eq(Array.new(3, 0))
    topic.score.should eq(0)
    doc.score.should eq(0)
    comment.score.should eq(0)

    reaction = SaveReaction.create!(user_id: author.id, topic_id: topic.id, reaction_type: "❤️")
    loaded = ReactionQuery.new.id(reaction.id).preload_topic.first

    loaded.topic.not_nil!.id.should eq(topic.id)
    loaded.comment_id.should be_nil
    loaded.doc_id.should be_nil
    TopicQuery.preload_reactions(topic).reactions.map(&.id).should eq([reaction.id])
  end

  it "creates reaction fields, generated scores and indexes from the initial migrations" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA reaction_schema_spec"
      AppDatabase.exec "SET LOCAL search_path TO reaction_schema_spec, public"
      AppDatabase.exec "CREATE TABLE users (id bigint PRIMARY KEY, topics_count integer NOT NULL DEFAULT 0)"
      AppDatabase.exec "CREATE TABLE spaces (id bigint PRIMARY KEY, topics_count integer NOT NULL DEFAULT 0)"
      migrations = [
        CreateDocs::V20250309141337.new,
        CreateTopics::V20260908090000.new,
        CreateCommentSections::V20260908095000.new,
        CreateComments::V20260908100000.new,
        CreateReactions::V20260908101000.new,
      ]

      migrations.each do |migration|
        migration.migrate
        migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      end

      AppDatabase.exec "INSERT INTO users (id) VALUES (1)"
      AppDatabase.exec "INSERT INTO spaces (id) VALUES (1)"
      AppDatabase.exec <<-SQL
        INSERT INTO nodes (id, name, slug, summary, color, created_at, updated_at)
        VALUES (1, 'Node', 'node', 'Node', '#16a34a', now(), now())
        SQL
      AppDatabase.exec <<-SQL
        INSERT INTO topics (id, space_id, user_id, node_id, title, content, created_at, updated_at)
        VALUES (1, 1, 1, 1, 'Topic', 'Body', now(), now())
        SQL
      AppDatabase.exec <<-SQL
        INSERT INTO docs (id, path_index, reaction_counts, created_at, updated_at)
        VALUES (1, '/docs/reaction-schema', '{"👍":0,"❤️":1,"👎":3}', now(), now())
        SQL
      AppDatabase.exec <<-SQL
        INSERT INTO comment_sections (id, topic_id, target_available, created_at, updated_at)
        VALUES (1, 1, true, now(), now())
        SQL
      AppDatabase.exec <<-SQL
        INSERT INTO comments (id, comment_section_id, user_id, content, created_at, updated_at)
        VALUES (1, 1, 1, 'Comment', now(), now())
        SQL
      comment_defaults = JSON.parse(AppDatabase.query_one("SELECT reaction_counts::text FROM comments WHERE id = 1", as: String)).as_h
      comment_defaults.keys.to_set.should eq(["❤️", "👍", "👎", "😄", "😕", "👀️", "🎉"].to_set)
      comment_defaults.values.all? { |count| count.as_i.zero? }.should be_true
      AppDatabase.query_one("SELECT score FROM comments WHERE id = 1", as: Int32).should eq(0)
      AppDatabase.exec %(UPDATE comments SET reaction_counts = '{"👍":2,"❤️":3,"👎":1}' WHERE id = 1)

      AppDatabase.exec <<-SQL
        INSERT INTO reactions (user_id, doc_id, reaction_type, created_at, updated_at)
        VALUES (1, 1, '❤️', now(), now())
        SQL

      AppDatabase.query_one("SELECT score FROM comments WHERE id = 1", as: Int32).should eq(4)
      AppDatabase.query_one("SELECT score FROM docs WHERE id = 1", as: Int32).should eq(-2)
      AppDatabase.query_one("SELECT score FROM topics WHERE id = 1", as: Int32).should eq(0)
      counts = JSON.parse(AppDatabase.query_one("SELECT reaction_counts::text FROM topics WHERE id = 1", as: String))
      counts.as_h.size.should eq(7)
      counts.as_h.values.all? { |count| count.as_i.zero? }.should be_true

      AppDatabase.query_one(<<-SQL, as: Int64).should eq(3)
        SELECT COUNT(*) FROM pg_attribute
        WHERE attrelid IN ('comments'::regclass, 'docs'::regclass, 'topics'::regclass)
          AND attname = 'score' AND attgenerated = 's' AND attnotnull
        SQL

      [:comments, :docs, :topics].each do |table|
        AppDatabase.query_one(<<-SQL, as: Int32).should eq(5)
          UPDATE #{table} SET reaction_counts = '{"👍":3,"❤️":4,"👎":2}'
          WHERE id = 1 RETURNING score
          SQL
        AppDatabase.query_one(<<-SQL, as: Int32).should eq(-1)
          UPDATE #{table} SET reaction_counts = '{"👎":1}'
          WHERE id = 1 RETURNING score
          SQL
        AppDatabase.query_one(<<-SQL, as: Int32).should eq(0)
          UPDATE #{table} SET reaction_counts = '{}'
          WHERE id = 1 RETURNING score
          SQL
      end

      indexes = AppDatabase.query_all("SELECT indexdef FROM pg_indexes WHERE schemaname = 'reaction_schema_spec'", as: String)

      indexes.any?(&.includes?("(comment_section_id, score, id)")).should be_true
      indexes.any?(&.includes?("(root_id, score, id)")).should be_true
      indexes.any? { |index| index.includes?("ON reaction_schema_spec.topics") && index.includes?("(score, id)") }.should be_true
      indexes.any? { |index| index.includes?("ON reaction_schema_spec.docs") && index.includes?("(score, id)") }.should be_false
      indexes.any? { |index| index.includes?("UNIQUE INDEX") && index.includes?("(reaction_type, user_id, topic_id)") }.should be_true
      indexes.any? { |index| index.includes?("topics_pinned_at_index") && index.includes?("(pinned_at) WHERE (pinned_at IS NOT NULL)") }.should be_true

      constraints = AppDatabase.query_all("SELECT conname::text FROM pg_constraint WHERE conrelid = 'reactions'::regclass", as: String)
      constraints.should contain("reactions_comment_id_fkey")
      constraints.should contain("reactions_doc_id_fkey")
      constraints.should contain("reactions_topic_id_fkey")
      constraints.should contain("reactions_doc_id_comment_id_topic_id_check")

      AppDatabase.exec <<-SQL
        INSERT INTO reactions (user_id, topic_id, reaction_type, created_at, updated_at)
        VALUES (1, 1, '❤️', now(), now())
        SQL
      AppDatabase.exec "SAVEPOINT duplicate_topic_reaction"

      error = expect_raises(PQ::PQError) do
        AppDatabase.exec <<-SQL
          INSERT INTO reactions (user_id, topic_id, reaction_type, created_at, updated_at)
          VALUES (1, 1, '❤️', now(), now())
          SQL
      end

      AppDatabase.exec "ROLLBACK TO SAVEPOINT duplicate_topic_reaction"
      AppDatabase.exec "RELEASE SAVEPOINT duplicate_topic_reaction"
      error.message.to_s.should contain("reactions_reaction_type_user_id_topic_id_index")

      migrations.reverse_each do |migration|
        migration.reset_prepared_statements
        migration.rollback
        migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      end

      AppDatabase.query_all("SELECT tablename FROM pg_tables WHERE schemaname = 'reaction_schema_spec' ORDER BY tablename", as: String).should eq(["spaces", "users"])

      AppDatabase.rollback
    end
  end
end
