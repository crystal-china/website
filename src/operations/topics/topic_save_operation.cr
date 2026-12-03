class Topic::SaveOperation
  include ContentSave

  attribute actor_id : Int64

  before_save prepare_rendered_content

  before_save do
    validate_required actor_id if !new_record? && (title.changed? || content.changed?)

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
    if new_record?
      ContentRevisions.record(source: topic, editor_id: topic.user_id)
    elsif title.changed? || content.changed?
      ContentRevisions.record(source: topic, editor_id: actor_id.value.not_nil!)
    end

    sync_topic_references(record: topic)
  end
end
