class UpdateCommentReactionCounts < Comment::SaveOperation
  permit_columns reaction_counts
end
