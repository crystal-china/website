class Shared::ReactionsUpdated < BaseComponent
  needs comment_id : Int64? = nil
  needs doc_id : Int64? = nil
  needs topic_id : Int64? = nil
  needs reaction_counts_hash : Hash(String, Int32)
  needs selected_reaction_types : Array(String)

  # 更新表情按钮及当前内容的得分。
  def render : Nil
    tag(
      "hx-partial",
      hx_target: "closest div",
      hx_swap: "innerHTML show:none"
    ) do
      mount(
        Shared::ReactionButtons,
        comment_id: comment_id,
        doc_id: doc_id,
        topic_id: topic_id,
        reaction_counts_hash: reaction_counts_hash,
        selected_reaction_types: selected_reaction_types
      )
    end

    if (id = topic_id)
      score_id = "topic-#{id}-score"
      compact = false
    elsif (id = comment_id)
      score_id = "comment-#{id}-score"
      compact = true
    elsif (id = doc_id)
      score_id = "doc-#{id}-score"
      compact = true
    else
      return
    end

    tag(
      "hx-partial",
      hx_target: "##{score_id}",
      hx_swap: "outerHTML show:none"
    ) do
      mount(
        Shared::ScoreCard,
        id: score_id,
        score: reaction_counts_hash["👍"] + reaction_counts_hash["❤️"] - reaction_counts_hash["👎"],
        compact: compact
      )
    end
  end
end
