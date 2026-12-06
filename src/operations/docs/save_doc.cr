class SaveDoc < Doc::SaveOperation
  before_save do
    content.allow_blank = true
  end

  after_save create_comment_section, if: :new_record?

  private def create_comment_section(doc : Doc) : Nil
    DocNavigation.load

    SaveCommentSection.create!(
      doc_id: doc.id,
      source_title: DocNavigation.pages_by_path[doc.path_index]?.try(&.title) || doc.path_index,
      target_available: !doc.content.nil?
    )
  end
end
