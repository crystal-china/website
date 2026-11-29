class UpdateDocReactionCounts < Doc::SaveOperation
  permit_columns reaction_counts
end
