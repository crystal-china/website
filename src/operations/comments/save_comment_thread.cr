class SaveCommentSection < CommentSection::SaveOperation
  permit_columns doc_id, topic_id
end
