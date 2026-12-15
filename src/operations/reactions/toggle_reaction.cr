class ToggleReaction < Avram::Operation
  needs user_id : Int64
  needs reaction_type : String
  needs comment_id : Int64? = nil
  needs doc_id : Int64? = nil
  needs topic_id : Int64? = nil

  enum RejectionReason
    InvalidTarget
    TargetUnavailable
    Withdrawn
    InvalidReactionType
  end

  getter rejection_reason : RejectionReason?

  # 切换用户对评论、文档或主题的表情反馈，同时更新记录和计数；👍、❤️ 可共存，但都与 👎 互斥。
  def run : NamedTuple(reaction_counts_hash: Hash(String, Int32), selected_reaction_types: Array(String))?
    if {comment_id, doc_id, topic_id}.count { |id| !id.nil? } != 1
      @rejection_reason = RejectionReason::InvalidTarget

      return nil
    end

    if (id = comment_id)
      toggle_comment_reaction(id)
    elsif (id = doc_id)
      toggle_doc_reaction(id)
    else
      toggle_topic_reaction(topic_id: topic_id.not_nil!)
    end
  end

  private def toggle_comment_reaction(comment_id : Int64) : NamedTuple(reaction_counts_hash: Hash(String, Int32), selected_reaction_types: Array(String))?
    reaction_counts_hash = {} of String => Int32
    selected_reaction_types = [] of String

    transaction_committed = AppDatabase.transaction do
      comment = CommentQuery.new.id(comment_id).for_update.first

      unless CommentQuery.new.id(comment.id).publicly_visible_comments.any?
        @rejection_reason = RejectionReason::TargetUnavailable

        AppDatabase.rollback
      end

      if comment.withdrawn?
        @rejection_reason = RejectionReason::Withdrawn

        AppDatabase.rollback
      end

      selected_reaction_types = toggle_reaction(comment)
    end

    return nil unless transaction_committed

    {reaction_counts_hash: reaction_counts_hash, selected_reaction_types: selected_reaction_types}
  end

  private def toggle_doc_reaction(doc_id : Int64) : NamedTuple(reaction_counts_hash: Hash(String, Int32), selected_reaction_types: Array(String))?
    reaction_counts_hash = {} of String => Int32
    selected_reaction_types = [] of String

    transaction_committed = AppDatabase.transaction do
      doc = DocQuery.new.id(doc_id).content.is_not_nil.for_update.first
      selected_reaction_types = toggle_reaction(doc)
    end

    return nil unless transaction_committed

    {reaction_counts_hash: reaction_counts_hash, selected_reaction_types: selected_reaction_types}
  end

  private def toggle_topic_reaction(*, topic_id : Int64) : NamedTuple(reaction_counts_hash: Hash(String, Int32), selected_reaction_types: Array(String))?
    reaction_counts_hash = {} of String => Int32
    selected_reaction_types = [] of String

    transaction_committed = AppDatabase.transaction do
      topic = TopicQuery.new.id(topic_id).for_update.first
      selected_reaction_types = toggle_reaction(topic)
    end

    return nil unless transaction_committed

    {reaction_counts_hash: reaction_counts_hash, selected_reaction_types: selected_reaction_types}
  end

  # 验证表情类型，切换目标记录的表情反馈并保存计数，返回用户投过的表情。
  private macro toggle_reaction(record)
    {% foreign_key = "#{record.id}_id".id %}

    begin
      reaction_counts_hash = Hash(String, Int32).from_json({{ record }}.reaction_counts.to_json)

      unless reaction_counts_hash.has_key?(reaction_type)
        @rejection_reason = RejectionReason::InvalidReactionType

        AppDatabase.rollback
      end

      %reactions = ReactionQuery.new.user_id(user_id).{{ foreign_key }}({{ record }}.id)

      if (%reaction = %reactions.reaction_type(reaction_type).first?)
        DeleteReaction.delete!(%reaction)

        reaction_counts_hash[reaction_type] -= 1
      else
        remove_conflicting_reactions(reactions: %reactions, reaction_counts_hash: reaction_counts_hash)

        SaveReaction.create!(
          user_id: user_id,
          {{ foreign_key }}: {{ record }}.id,
          reaction_type: reaction_type
        )

        reaction_counts_hash[reaction_type] += 1
      end

      {{ "Update#{record.stringify.capitalize.id}ReactionCounts".id }}.update!(
        {{ record }},
        reaction_counts: {{ record.stringify.capitalize.id }}::ReactionCounts.from_json(reaction_counts_hash.to_json)
      )

      %reactions.map(&.reaction_type)
    end
  end

  # 移除当前用户与本次表情互斥的反馈，并递减各自的缓存计数。
  private def remove_conflicting_reactions(*, reactions : ReactionQuery, reaction_counts_hash : Hash(String, Int32)) : Nil
    # 根据用户传入（点击）的 reaction_type，返回一个数组, 数组内 reaction 和传入的互斥。
    conflicting_types = case reaction_type
                        when "👎"
                          ["👍", "❤️"]
                        when "👍", "❤️"
                          ["👎"]
                        else
                          return
                        end

    # reactions 为当前这条评论的表情记录，这里找到互斥的所有记录， 删除这些记录，
    # 并更新 reaction_counts_hash 减 1
    reactions.reaction_type.in(conflicting_types).each do |reaction|
      DeleteReaction.delete!(reaction)

      reaction_counts_hash[reaction.reaction_type] -= 1
    end
  end
end
