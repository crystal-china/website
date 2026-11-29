class ToggleReaction < Avram::Operation
  needs user_id : Int64
  needs reaction_type : String
  needs comment_id : Int64? = nil
  needs doc_id : Int64? = nil

  enum RejectionReason
    InvalidTarget
    TargetUnavailable
    Withdrawn
    InvalidReactionType
  end

  getter rejection_reason : RejectionReason?

  # 切换用户对评论或文档的表情反馈，同时更新表情反馈记录、互斥的赞踩和目标计数。
  def run : NamedTuple(reaction_counts: Hash(String, Int32), reacted_types: Array(String))?
    if (comment_id && doc_id) || (comment_id.nil? && doc_id.nil?)
      @rejection_reason = RejectionReason::InvalidTarget

      return nil
    end

    if (id = comment_id)
      toggle_comment_reaction(id)
    else
      toggle_doc_reaction(doc_id.not_nil!)
    end
  end

  private def toggle_comment_reaction(comment_id : Int64) : NamedTuple(reaction_counts: Hash(String, Int32), reacted_types: Array(String))?
    reaction_counts = {} of String => Int32
    reacted_types = [] of String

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

      reaction_counts = Hash(String, Int32).from_json(comment.reaction_counts.to_json)

      unless reaction_counts.has_key?(reaction_type)
        @rejection_reason = RejectionReason::InvalidReactionType

        AppDatabase.rollback
      end

      reacted_types = toggle_reaction_and_update_counts(comment)
    end

    return nil unless transaction_committed

    {reaction_counts: reaction_counts, reacted_types: reacted_types}
  end

  private def toggle_doc_reaction(doc_id : Int64) : NamedTuple(reaction_counts: Hash(String, Int32), reacted_types: Array(String))?
    reaction_counts = {} of String => Int32
    reacted_types = [] of String

    transaction_committed = AppDatabase.transaction do
      doc = DocQuery.new.id(doc_id).content.is_not_nil.for_update.first
      reaction_counts = Hash(String, Int32).from_json(doc.reaction_counts.to_json)

      unless reaction_counts.has_key?(reaction_type)
        @rejection_reason = RejectionReason::InvalidReactionType

        AppDatabase.rollback
      end

      reacted_types = toggle_reaction_and_update_counts(doc)
    end

    return nil unless transaction_committed

    {reaction_counts: reaction_counts, reacted_types: reacted_types}
  end

  # 点赞时移除点踩，点踩时移除点赞，并递减对应计数。
  private def remove_opposite_reaction(reactions : ReactionQuery, reaction_counts : Hash(String, Int32)) : Nil
    return unless reaction_type.in?("👍", "👎")

    opposite_type = reaction_type == "👍" ? "👎" : "👍"

    if (opposite_reaction = reactions.reaction_type(opposite_type).first?)
      DeleteReaction.delete!(opposite_reaction)

      reaction_counts[opposite_type] -= 1
    end
  end

  # 按目标变量名称生成表情反馈切换及计数保存代码，返回用户投过的表情。
  private macro toggle_reaction_and_update_counts(record)
    {% foreign_key = "#{record.id}_id".id %}

    begin
      %reactions = ReactionQuery.new.user_id(user_id).{{ foreign_key }}({{ record }}.id)

      if (%reaction = %reactions.reaction_type(reaction_type).first?)
        DeleteReaction.delete!(%reaction)

        reaction_counts[reaction_type] -= 1
      else
        remove_opposite_reaction(%reactions, reaction_counts)

        SaveReaction.create!(
          user_id: user_id,
          {{ foreign_key }}: {{ record }}.id,
          reaction_type: reaction_type
        )

        reaction_counts[reaction_type] += 1
      end

      {{ "Update#{record.stringify.capitalize.id}ReactionCounts".id }}.update!(
        {{ record }},
        reaction_counts: {{ record.stringify.capitalize.id }}::ReactionCounts.from_json(reaction_counts.to_json)
      )

      %reactions.map(&.reaction_type)
    end
  end
end
