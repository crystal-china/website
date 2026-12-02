class Htmx::Reaction < BrowserAction
  param comment_id : Int64?
  param doc_id : Int64?
  param topic_id : Int64?
  param reaction_type : String

  patch "/htmx/reaction" do
    ToggleReaction.run(
      comment_id: comment_id,
      doc_id: doc_id,
      topic_id: topic_id,
      user_id: current_user.id,
      reaction_type: reaction_type
    ) do |operation, result|
      if (reason = operation.rejection_reason)
        return head 404 if reason.target_unavailable?
        return head 409 if reason.withdrawn?
        return head 400 if reason.invalid_target? || reason.invalid_reaction_type?
      end

      return head 500 if result.nil?

      component(
        Shared::ReactionsUpdated,
        comment_id: comment_id,
        doc_id: doc_id,
        topic_id: topic_id,
        reaction_counts_hash: result[:reaction_counts_hash],
        selected_reaction_types: result[:selected_reaction_types]
      )
    end
  end
end
