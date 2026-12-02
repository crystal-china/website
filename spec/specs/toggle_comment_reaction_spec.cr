require "../spec_helper"

private def comment_for_reaction_operation : Comment
  author = UserFactory.create
  doc = DocContent.sync("/docs/toggle-comment-reaction", "文档正文")

  CreateComment.create!(
    user_id: author.id,
    comment_section_id: doc.comment_section!.not_nil!.id,
    content: "评论正文"
  )
end

describe ToggleReaction do
  it "returns bad request for invalid targets and invalid comment reactions" do
    user = UserFactory.create
    comment = comment_for_reaction_operation
    doc = comment.comment_section!.doc.not_nil!
    path = "/htmx/reaction?backdoor_user_id=#{user.id}"
    client = ApiClient.new

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      client.patch(path, reaction_type: "👍").status_code.should eq(400)
      response = client.patch(
        path,
        comment_id: comment.id,
        doc_id: doc.id,
        reaction_type: "👍"
      )

      response.status_code.should eq(400)

      response = client.patch(
        path,
        comment_id: comment.id,
        reaction_type: "invalid"
      )

      response.status_code.should eq(400)
    end

    ReactionQuery.new.any?.should be_false
    comment.reload.reaction_counts.to_json.should eq(comment.reaction_counts.to_json)
    doc.reload.reaction_counts.to_json.should eq(doc.reaction_counts.to_json)
  end

  it "requires exactly one target without changing reactions or counts" do
    user = UserFactory.create
    comment = comment_for_reaction_operation
    doc = comment.comment_section!.doc.not_nil!

    [{nil, nil}, {comment.id, doc.id}].each do |comment_id, doc_id|
      ToggleReaction.run(
        comment_id: comment_id,
        doc_id: doc_id,
        user_id: user.id,
        reaction_type: "👍"
      ) do |operation, result|
        result.should be_nil
        operation.rejection_reason.should eq(ToggleReaction::RejectionReason::InvalidTarget)
      end
    end

    ReactionQuery.new.any?.should be_false
    comment.reload.reaction_counts.to_json.should eq(comment.reaction_counts.to_json)
    doc.reload.reaction_counts.to_json.should eq(doc.reaction_counts.to_json)
  end

  it "adds, switches and cancels reactions without an HTTP action" do
    user = UserFactory.create
    comment = comment_for_reaction_operation

    result = ToggleReaction.run!(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👎"
    )

    result[:reaction_counts_hash]["👎"].should eq(1)
    result[:selected_reaction_types].should eq(["👎"])
    comment.reload.reaction_counts.👎.should eq(1)

    result = ToggleReaction.run!(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    result[:reaction_counts_hash]["👎"].should eq(0)
    result[:reaction_counts_hash]["👍"].should eq(1)
    result[:selected_reaction_types].should eq(["👍"])
    ReactionQuery.new.comment_id(comment.id).map(&.reaction_type).should eq(["👍"])
    comment.reload.reaction_counts.👎.should eq(0)
    comment.reload.reaction_counts.👍.should eq(1)

    result = ToggleReaction.run!(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    result[:reaction_counts_hash]["👍"].should eq(0)
    result[:selected_reaction_types].should be_empty
    ReactionQuery.new.comment_id(comment.id).any?.should be_false
    comment.reload.reaction_counts.👍.should eq(0)
    comment.reload.edited_at.should be_nil
  end

  it "keeps other reactions and other users' reactions when switching thumbs" do
    user = UserFactory.create
    other = UserFactory.create
    comment = comment_for_reaction_operation

    [user, other].each do |reactor|
      ToggleReaction.run!(
        comment_id: comment.id,
        user_id: reactor.id,
        reaction_type: "👎"
      )
    end

    ToggleReaction.run!(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "😄"
    )

    result = ToggleReaction.run!(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    result[:selected_reaction_types].sort.should eq(["👍", "😄"].sort)
    ReactionQuery.new.comment_id(comment.id).user_id(other.id).map(&.reaction_type).should eq(["👎"])
    comment.reload.reaction_counts.👍.should eq(1)
    comment.reload.reaction_counts.👎.should eq(1)
    comment.reload.reaction_counts.😄.should eq(1)
  end

  it "keeps hearts and thumbs up compatible, but removes both when disliking" do
    user = UserFactory.create
    other = UserFactory.create
    comment = comment_for_reaction_operation
    other_types = ["👍", "❤️", "🎉"]

    other_types.each do |reaction_type|
      ToggleReaction.run!(comment_id: comment.id, user_id: other.id, reaction_type: reaction_type)
    end

    ToggleReaction.run!(comment_id: comment.id, user_id: user.id, reaction_type: "😄")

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
      result = ToggleReaction.run!(comment_id: comment.id, user_id: user.id, reaction_type: reaction_type)
      saved_comment = comment.reload
      saved_counts = Hash(String, Int32).from_json(saved_comment.reaction_counts.to_json)

      result[:selected_reaction_types].sort.should eq(expected_types.sort)
      ReactionQuery.new.comment_id(comment.id).user_id(user.id).map(&.reaction_type).sort.should eq(expected_types.sort)
      ReactionQuery.new.comment_id(comment.id).user_id(other.id).map(&.reaction_type).sort.should eq(other_types.sort)
      saved_counts.each do |type, count|
        count.should eq(expected_types.count(type) + other_types.count(type))
      end
      result[:reaction_counts_hash].should eq(saved_counts)
      saved_comment.score.should eq(expected_score)
      saved_comment.edited_at.should be_nil
    end
  end

  it "rejects invalid types, withdrawn comments and unavailable targets without changing reactions" do
    user = UserFactory.create
    comment = comment_for_reaction_operation

    ToggleReaction.run!(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👍"
    )

    reaction = ReactionQuery.new.comment_id(comment.id).first

    ToggleReaction.run(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "invalid"
    ) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(ToggleReaction::RejectionReason::InvalidReactionType)
    end

    Comment::SaveOperation.update!(comment, withdrawn: true)

    ToggleReaction.run(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👎"
    ) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(ToggleReaction::RejectionReason::Withdrawn)
    end

    Comment::SaveOperation.update!(comment.reload, withdrawn: false)
    SaveDoc.update!(comment.comment_section!.doc.not_nil!, content: nil)

    ToggleReaction.run(
      comment_id: comment.id,
      user_id: user.id,
      reaction_type: "👎"
    ) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(ToggleReaction::RejectionReason::TargetUnavailable)
    end

    ReactionQuery.new.comment_id(comment.id).map(&.id).should eq([reaction.id])
    comment.reload.reaction_counts.👍.should eq(1)
    comment.reload.reaction_counts.👎.should eq(0)
  end
end
