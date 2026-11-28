class Topic::SaveOperation
  include ContentSave

  before_save prepare_rendered_content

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

  after_save do |topic|
    sync_topic_references(record: topic)
  end
end
