class Shared::ReactionsUpdated < BaseComponent
  needs comment_id : Int64? = nil
  needs doc_id : Int64? = nil
  needs topic_id : Int64? = nil
  needs reaction_counts_hash : Hash(String, Int32)
  needs selected_reaction_types : Array(String)

  # 更新当前内容的表情按钮；主题额外更新右侧得分卡片。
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
      tag(
        "hx-partial",
        hx_target: "#topic-#{id}-score",
        hx_swap: "outerHTML show:none"
      ) do
        mount(
          Forum::ScoreCard,
          topic_id: id,
          score: reaction_counts_hash["👍"] + reaction_counts_hash["❤️"] - reaction_counts_hash["👎"]
        )
      end
    end
  end
end
