require "../spec_helper"

private def topic_for_reaction_operation(*, author : User) : Topic
  node = SaveNode.create!(name: "Topic reactions", slug: "topic-reactions", summary: "Reactions", color: "#16a34a", position: 0)

  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Topic reactions", content: "Topic body")
end

describe ToggleReaction do
  it "uses the shared reaction rules and counts without editing the topic or notifying users" do
    author = UserFactory.create
    user = UserFactory.create
    other = UserFactory.create
    topic = topic_for_reaction_operation(author: author)
    other_types = ["👍", "❤️", "😄", "🎉", "😕", "👀️"]
    notifications_count = NotificationQuery.new.select_count

    other_types.each do |reaction_type|
      ToggleReaction.run!(topic_id: topic.id, user_id: other.id, reaction_type: reaction_type)
    end

    ToggleReaction.run!(topic_id: topic.id, user_id: user.id, reaction_type: "😄")

    [
      {"👍", ["😄", "👍"], 3},
      {"❤️", ["😄", "👍", "❤️"], 4},
      {"👎", ["😄", "👎"], 1},
      {"👎", ["😄"], 2},
      {"❤️", ["😄", "❤️"], 3},
      {"👍", ["😄", "❤️", "👍"], 4},
      {"❤️", ["😄", "👍"], 3},
      {"👎", ["😄", "👎"], 1},
      {"❤️", ["😄", "❤️"], 3},
      {"❤️", ["😄"], 2},
    ].each do |reaction_type, expected_types, expected_score|
      result = ToggleReaction.run!(topic_id: topic.id, user_id: user.id, reaction_type: reaction_type)
      saved_topic = topic.reload
      saved_counts = Hash(String, Int32).from_json(saved_topic.reaction_counts.to_json)

      result[:selected_reaction_types].sort.should eq(expected_types.sort)
      ReactionQuery.new.topic_id(topic.id).user_id(user.id).map(&.reaction_type).sort.should eq(expected_types.sort)
      ReactionQuery.new.topic_id(topic.id).user_id(other.id).map(&.reaction_type).sort.should eq(other_types.sort)
      saved_counts.each do |type, count|
        count.should eq(expected_types.count(type) + other_types.count(type))
      end
      result[:reaction_counts_hash].should eq(saved_counts)
      saved_topic.score.should eq(expected_score)
      saved_topic.title.should eq(topic.title)
      saved_topic.content.should eq(topic.content)
      saved_topic.content_html.should eq(topic.content_html)
      saved_topic.edited_at.should be_nil
      saved_topic.last_active_at.should eq(topic.last_active_at)
      saved_topic.replies_count.should eq(0)
    end

    NotificationQuery.new.select_count.should eq(notifications_count)
  end

  it "requires exactly one comment, document, or topic without changing any reactions or counts" do
    user = UserFactory.create
    topic = topic_for_reaction_operation(author: user)
    doc = SaveDoc.create!(path_index: "/docs/topic-reaction-targets", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: user.id, comment_section_id: section.id, content: "Comment")
    ToggleReaction.run!(topic_id: topic.id, user_id: user.id, reaction_type: "👍")
    reaction = ReactionQuery.new.topic_id(topic.id).first
    topic = topic.reload

    [
      {nil, nil, nil},
      {comment.id, doc.id, nil},
      {comment.id, nil, topic.id},
      {nil, doc.id, topic.id},
      {comment.id, doc.id, topic.id},
    ].each do |comment_id, doc_id, topic_id|
      ToggleReaction.run(
        comment_id: comment_id,
        doc_id: doc_id,
        topic_id: topic_id,
        user_id: user.id,
        reaction_type: "👎"
      ) do |operation, result|
        result.should be_nil
        operation.rejection_reason.should eq(ToggleReaction::RejectionReason::InvalidTarget)
      end
    end

    ReactionQuery.new.map(&.id).should eq([reaction.id])
    topic.reload.reaction_counts.to_json.should eq(topic.reaction_counts.to_json)
    topic.reload.score.should eq(1)
    doc.reload.reaction_counts.to_json.should eq(doc.reaction_counts.to_json)
    comment.reload.reaction_counts.to_json.should eq(comment.reaction_counts.to_json)
  end

  it "rejects invalid reactions, missing topics, and deleted topics without changing existing reactions" do
    user = UserFactory.create
    topic = topic_for_reaction_operation(author: user)
    ToggleReaction.run!(topic_id: topic.id, user_id: user.id, reaction_type: "❤️")
    reaction = ReactionQuery.new.topic_id(topic.id).first

    ToggleReaction.run(topic_id: topic.id, user_id: user.id, reaction_type: "invalid") do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(ToggleReaction::RejectionReason::InvalidReactionType)
    end

    expect_raises(Avram::RecordNotFoundError) do
      ToggleReaction.run!(topic_id: 0_i64, user_id: user.id, reaction_type: "👍")
    end

    DeleteTopic.delete!(topic)

    expect_raises(Avram::RecordNotFoundError) do
      ToggleReaction.run!(topic_id: topic.id, user_id: user.id, reaction_type: "👎")
    end

    ReactionQuery.new.topic_id(topic.id).map(&.id).should eq([reaction.id])
    deleted_topic = TopicQuery.new.only_soft_deleted.id(topic.id).first
    deleted_topic.reaction_counts.❤️.should eq(1)
    deleted_topic.reaction_counts.👍.should eq(0)
    deleted_topic.reaction_counts.👎.should eq(0)
    deleted_topic.score.should eq(1)
  end

  it "allows reactions on closed topics, including reactions from their author" do
    author = UserFactory.create
    other = UserFactory.create
    topic = topic_for_reaction_operation(author: author)
    SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed)

    ToggleReaction.run!(topic_id: topic.id, user_id: author.id, reaction_type: "❤️")
    result = ToggleReaction.run!(topic_id: topic.id, user_id: other.id, reaction_type: "👎")

    result[:selected_reaction_types].should eq(["👎"])
    result[:reaction_counts_hash]["❤️"].should eq(1)
    result[:reaction_counts_hash]["👎"].should eq(1)
    topic.reload.closed?.should be_true
    topic.reload.score.should eq(0)
  end
end
