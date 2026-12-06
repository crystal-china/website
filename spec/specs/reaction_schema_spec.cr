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

  it "uses database defaults and generated scores for every content type" do
    AppDatabase.transaction do
      author = UserFactory.create
      node = SaveNode.create!(name: "Database reactions", slug: "database-reactions", summary: "Reactions", color: "#16a34a", position: 0)
      topic_id = AppDatabase.query_one(<<-SQL, Space::DEFAULT_ID, author.id, node.id, as: Int64)
        INSERT INTO topics (space_id, user_id, node_id, title, content, created_at, updated_at)
        VALUES ($1, $2, $3, 'Topic', 'Body', now(), now())
        RETURNING id
        SQL
      doc_id = AppDatabase.query_one(<<-SQL, as: Int64)
        INSERT INTO docs (path_index, content, created_at, updated_at)
        VALUES ('/docs/database-reactions', 'Body', now(), now())
        RETURNING id
        SQL
      section = SaveCommentSection.create!(topic_id: topic_id, source_title: "Topic", target_available: true)
      comment_id = AppDatabase.query_one(<<-SQL, section.id, author.id, as: Int64)
        INSERT INTO comments (comment_section_id, user_id, content, created_at, updated_at)
        VALUES ($1, $2, 'Comment', now(), now())
        RETURNING id
        SQL

      {"comments" => comment_id, "docs" => doc_id, "topics" => topic_id}.each do |table, id|
        counts = JSON.parse(AppDatabase.query_one("SELECT reaction_counts::text FROM #{table} WHERE id = $1", id, as: String)).as_h
        expected_types = table == "docs" ? ["❤️", "👍", "👎"] : ["❤️", "👍", "👎", "😄", "😕", "👀️", "🎉"]

        counts.keys.to_set.should eq(expected_types.to_set)
        counts.values.all? { |count| count.as_i.zero? }.should be_true
        AppDatabase.query_one("SELECT score FROM #{table} WHERE id = $1", id, as: Int32).should eq(0)
        AppDatabase.query_one(<<-SQL, id, as: Int32).should eq(4)
          UPDATE #{table} SET reaction_counts = '{"👍":2,"❤️":3,"👎":1}'
          WHERE id = $1 RETURNING score
          SQL
        AppDatabase.query_one(<<-SQL, id, as: Int32).should eq(-2)
          UPDATE #{table} SET reaction_counts = '{"👍":0,"❤️":1,"👎":3}'
          WHERE id = $1 RETURNING score
          SQL
        AppDatabase.query_one(<<-SQL, id, as: Int32).should eq(5)
          UPDATE #{table} SET reaction_counts = '{"👍":3,"❤️":4,"👎":2}'
          WHERE id = $1 RETURNING score
          SQL
        AppDatabase.query_one(<<-SQL, id, as: Int32).should eq(-1)
          UPDATE #{table} SET reaction_counts = '{"👎":1}'
          WHERE id = $1 RETURNING score
          SQL
        AppDatabase.query_one(<<-SQL, id, as: Int32).should eq(0)
          UPDATE #{table} SET reaction_counts = '{}'
          WHERE id = $1 RETURNING score
          SQL
      end

      AppDatabase.query_one(<<-SQL, as: Int64).should eq(3)
        SELECT COUNT(*) FROM pg_attribute
        WHERE attrelid IN ('comments'::regclass, 'docs'::regclass, 'topics'::regclass)
          AND attname = 'score' AND attgenerated = 's' AND attnotnull
        SQL

      AppDatabase.rollback
    end
  end

  it "has the indexes and foreign keys required for reaction targets and score ordering" do
    indexes = {"comments", "docs", "topics", "reactions"}.to_h do |table|
      definitions = AppDatabase.query_all(
        "SELECT indexdef FROM pg_indexes WHERE schemaname = current_schema() AND tablename = $1",
        table,
        as: String
      )

      {table, definitions}
    end

    indexes["comments"].any?(&.includes?("(comment_section_id, score, id)")).should be_true
    indexes["comments"].any?(&.includes?("(root_id, score, id)")).should be_true
    indexes["topics"].any?(&.includes?("(score, id)")).should be_true
    indexes["docs"].any?(&.includes?("(score, id)")).should be_false
    indexes["reactions"].any? { |index| index.includes?("UNIQUE INDEX") && index.includes?("(reaction_type, user_id, topic_id)") }.should be_true
    indexes["topics"].any? { |index| index.includes?("topics_pinned_at_index") && index.includes?("(pinned_at) WHERE (pinned_at IS NOT NULL)") }.should be_true

    constraints = AppDatabase.query_all("SELECT conname::text FROM pg_constraint WHERE conrelid = 'reactions'::regclass", as: String)
    constraints.should contain("reactions_comment_id_fkey")
    constraints.should contain("reactions_doc_id_fkey")
    constraints.should contain("reactions_topic_id_fkey")
    constraints.should contain("reactions_doc_id_comment_id_topic_id_check")
  end

  it "rejects duplicate reactions from the same user on the same topic" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Unique reactions", slug: "unique-reactions", summary: "Reactions", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Unique reactions", content: "Body")

    AppDatabase.transaction do
      AppDatabase.exec <<-SQL, author.id, topic.id
        INSERT INTO reactions (user_id, topic_id, reaction_type, created_at, updated_at)
        VALUES ($1, $2, '❤️', now(), now())
        SQL
      AppDatabase.exec "SAVEPOINT duplicate_topic_reaction"

      error = expect_raises(PQ::PQError) do
        AppDatabase.exec <<-SQL, author.id, topic.id
          INSERT INTO reactions (user_id, topic_id, reaction_type, created_at, updated_at)
          VALUES ($1, $2, '❤️', now(), now())
          SQL
      end

      AppDatabase.exec "ROLLBACK TO SAVEPOINT duplicate_topic_reaction"
      AppDatabase.exec "RELEASE SAVEPOINT duplicate_topic_reaction"
      error.message.to_s.should contain("reactions_reaction_type_user_id_topic_id_index")

      AppDatabase.rollback
    end
  end
end
