class CreateComment < Comment::SaveOperation
  permit_columns comment_section_id, content

  before_save do
    validate_comment_target
    initialize_reaction_counts

    validate_required user_id, content, comment_section_id
  end
end
