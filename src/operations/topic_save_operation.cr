class Topic::SaveOperation
  include StoredContentHtml

  before_save do
    validate_size_of title, max: Topic::MAX_TITLE_LENGTH
  end
end
