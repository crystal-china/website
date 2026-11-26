class Topic::SaveOperation
  include ContentSaveCallbacks

  before_save do
    validate_size_of(
      title,
      max: Topic::MAX_TITLE_LENGTH,
      message: r("validations.topic_title_length").t(
        max: Topic::MAX_TITLE_LENGTH.to_s,
        current: title.value.to_s.size.to_s
      )
    )
  end
end
