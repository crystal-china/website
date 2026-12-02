class UpdateTopicReactionCounts < Topic::SaveOperation
  permit_columns reaction_counts
end
