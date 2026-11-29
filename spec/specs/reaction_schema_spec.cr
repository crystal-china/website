require "../spec_helper"

describe "Reaction schema" do
  it "initializes topic reactions and scores for every content type" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Reaction schema", slug: "reaction-schema", summary: "Reactions", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Topic reactions", content: "Body")
    doc = SaveDoc.create!(path_index: "/docs/reaction-schema", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Comment")
    counts = Hash(String, Int32).from_json(topic.reaction_counts.to_json)

    counts.keys.should eq(["❤️", "👍", "👎", "😄", "🎉", "😕", "👀️"])
    counts.values.should eq(Array.new(7, 0))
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

  it "generates scores, indexes rankings, and preserves existing reactions on rollback" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA reaction_schema_spec"
      AppDatabase.exec "SET LOCAL search_path TO reaction_schema_spec"
      AppDatabase.exec "CREATE TABLE topics (id bigint PRIMARY KEY, soft_deleted_at timestamptz)"
      AppDatabase.exec "CREATE TABLE docs (id bigint PRIMARY KEY, reaction_counts jsonb NOT NULL)"
      AppDatabase.exec <<-SQL
        CREATE TABLE comments (
          id bigint PRIMARY KEY,
          comment_section_id bigint,
          root_id bigint,
          soft_deleted_at timestamptz,
          reaction_counts jsonb NOT NULL
        )
        SQL
      AppDatabase.exec <<-SQL
        CREATE TABLE reactions (
          id bigserial PRIMARY KEY,
          user_id bigint NOT NULL,
          doc_id bigint,
          comment_id bigint,
          reaction_type text NOT NULL
        )
        SQL
      migration = AddTopicReactionsAndScores::V20261129130000.new
      migration.require_nullability_relation(:exactly_one_non_null, :reactions, ["doc_id", "comment_id"])
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.exec "INSERT INTO topics (id) VALUES (1)"
      AppDatabase.exec %(INSERT INTO docs (id, reaction_counts) VALUES (1, '{"👍":0,"❤️":1,"👎":3}'))
      AppDatabase.exec %(INSERT INTO comments (id, comment_section_id, reaction_counts) VALUES (1, 1, '{"👍":2,"❤️":3,"👎":1}'))
      AppDatabase.exec "INSERT INTO reactions (user_id, doc_id, reaction_type) VALUES (1, 1, '❤️')"

      migration.reset_prepared_statements
      migration.migrate
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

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
      indexes.any? { |index| index.includes?("ON reaction_schema_spec.docs") && index.includes?("(score, id)") }.should be_true
      indexes.any? { |index| index.includes?("UNIQUE INDEX") && index.includes?("(reaction_type, user_id, topic_id)") }.should be_true

      AppDatabase.exec "INSERT INTO reactions (user_id, topic_id, reaction_type) VALUES (1, 1, '❤️')"
      AppDatabase.exec "SAVEPOINT duplicate_topic_reaction"

      error = expect_raises(PQ::PQError) do
        AppDatabase.exec "INSERT INTO reactions (user_id, topic_id, reaction_type) VALUES (1, 1, '❤️')"
      end

      AppDatabase.exec "ROLLBACK TO SAVEPOINT duplicate_topic_reaction"
      AppDatabase.exec "RELEASE SAVEPOINT duplicate_topic_reaction"
      error.message.to_s.should contain("reactions_reaction_type_user_id_topic_id_index")

      migration.reset_prepared_statements
      migration.rollback
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.query_one("SELECT COUNT(*) FROM reactions", as: Int64).should eq(1)
      AppDatabase.query_one("SELECT doc_id FROM reactions", as: Int64).should eq(1)
      AppDatabase.query_one(<<-SQL, as: Int64).should eq(0)
        SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema = 'reaction_schema_spec'
          AND (column_name = 'score'
               OR (table_name = 'topics' AND column_name = 'reaction_counts')
               OR (table_name = 'reactions' AND column_name = 'topic_id'))
        SQL

      AppDatabase.rollback
    end
  end
end
