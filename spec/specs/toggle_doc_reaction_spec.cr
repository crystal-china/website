require "../spec_helper"

describe ToggleReaction do
  it "keeps the three document reactions and their existing counts" do
    counts = Doc::ReactionCounts.from_json(%({"👍":2,"👎":1,"❤️":3}))
    serialized = Hash(String, Int32).from_json(counts.to_json)

    serialized.should eq({
      "❤️" => 3,
      "👍"  => 2,
      "👎"  => 1,
    })
    serialized.keys.should eq(["❤️", "👍", "👎"])
  end

  it "rejects comment-only reactions on documents without creating reactions" do
    user = UserFactory.create
    doc = DocContent.sync("/docs/doc-reaction-types", "正文")

    ["😄", "🎉", "😕", "👀️"].each do |reaction_type|
      ToggleReaction.run(
        doc_id: doc.id,
        user_id: user.id,
        reaction_type: reaction_type
      ) do |operation, result|
        result.should be_nil
        operation.rejection_reason.should eq(ToggleReaction::RejectionReason::InvalidReactionType)
      end

      ReactionQuery.new.doc_id(doc.id).any?.should be_false
      Hash(String, Int32).from_json(doc.reload.reaction_counts.to_json).values.should eq([0, 0, 0])
    end
  end

  it "uses the shared heart and thumbs rules without changing other users' reactions" do
    user = UserFactory.create
    other = UserFactory.create
    doc = DocContent.sync("/docs/toggle-doc-reaction", "")

    [user, other].each do |reactor|
      ToggleReaction.run!(
        doc_id: doc.id,
        user_id: reactor.id,
        reaction_type: "👎"
      )
    end

    result = ToggleReaction.run!(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "❤️"
    )

    result[:selected_reaction_types].should eq(["❤️"])
    result[:reaction_counts_hash]["👎"].should eq(1)
    doc.reload.score.should eq(0)

    result = ToggleReaction.run!(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    result[:selected_reaction_types].sort.should eq(["👍", "❤️"].sort)
    result[:reaction_counts_hash]["👍"].should eq(1)
    result[:reaction_counts_hash]["👎"].should eq(1)
    result[:reaction_counts_hash]["❤️"].should eq(1)
    ReactionQuery.new.doc_id(doc.id).user_id(other.id).map(&.reaction_type).should eq(["👎"])
    doc.reload.reaction_counts.👍.should eq(1)
    doc.reload.reaction_counts.👎.should eq(1)
    doc.reload.reaction_counts.❤️.should eq(1)
    doc.reload.score.should eq(1)

    result = ToggleReaction.run!(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    result[:selected_reaction_types].should eq(["❤️"])
    result[:reaction_counts_hash]["👍"].should eq(0)
    ReactionQuery.new.doc_id(doc.id).user_id(user.id).map(&.reaction_type).should eq(["❤️"])
    doc.reload.reaction_counts.👍.should eq(0)
    doc.reload.reaction_counts.👎.should eq(1)
    doc.reload.reaction_counts.❤️.should eq(1)
    doc.reload.score.should eq(0)

    result = ToggleReaction.run!(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "👎"
    )

    result[:selected_reaction_types].should eq(["👎"])
    result[:reaction_counts_hash]["👍"].should eq(0)
    result[:reaction_counts_hash]["❤️"].should eq(0)
    result[:reaction_counts_hash]["👎"].should eq(2)
    doc.reload.score.should eq(-2)
    ReactionQuery.new.doc_id(doc.id).user_id(other.id).map(&.reaction_type).should eq(["👎"])

    result = ToggleReaction.run!(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "👎"
    )

    result[:selected_reaction_types].should be_empty
    result[:reaction_counts_hash]["👍"].should eq(0)
    result[:reaction_counts_hash]["❤️"].should eq(0)
    result[:reaction_counts_hash]["👎"].should eq(1)
    doc.reload.score.should eq(-1)
    doc.reload.content.should eq(doc.content)
    doc.reload.content_updated_at.should eq(doc.content_updated_at)
  end

  it "rejects invalid types and missing documents without changing existing reactions" do
    user = UserFactory.create
    doc = DocContent.sync("/docs/toggle-doc-reaction-rejected", "正文")

    ToggleReaction.run!(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    reaction = ReactionQuery.new.doc_id(doc.id).first

    ToggleReaction.run(
      doc_id: doc.id,
      user_id: user.id,
      reaction_type: "invalid"
    ) do |_operation, result|
      result.should be_nil
    end

    expect_raises(Avram::RecordNotFoundError) do
      ToggleReaction.run!(
        doc_id: 0_i64,
        user_id: user.id,
        reaction_type: "👍"
      )
    end

    SaveDoc.update!(doc, content: nil)

    expect_raises(Avram::RecordNotFoundError) do
      ToggleReaction.run!(
        doc_id: doc.id,
        user_id: user.id,
        reaction_type: "👎"
      )
    end

    ReactionQuery.new.doc_id(doc.id).map(&.id).should eq([reaction.id])
    doc.reload.reaction_counts.👍.should eq(1)
    doc.reload.reaction_counts.👎.should eq(0)
  end
end
