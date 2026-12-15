module TopicReferences
  # 保存当前正文实际引用的主题，删除已移除的引用，返回本次新增引用的目标，供通知使用。
  def self.sync(source : Topic | Comment, topic_ids : Set(Int64)) : Array(Topic)
    source_topic_id = source.is_a?(Topic) ? source.id : nil
    source_comment_id = source.is_a?(Comment) ? source.id : nil
    own_topic_id = source.is_a?(Topic) ? source.id : source.comment_section.topic_id

    targets = if topic_ids.empty?
                [] of Topic
              else
                _targets_query = TopicQuery.new.id.in(topic_ids)
                _targets_query = _targets_query.id.not.eq(own_topic_id) if own_topic_id

                _targets_query.results
              end

    source_references_query = TopicReferenceQuery.new.from_source(source)
    existing_topic_ids = source_references_query.map(&.topic_id).to_set
    target_ids = targets.map(&.id).to_set
    removed_topic_ids = existing_topic_ids - target_ids

    source_references_query.topic_id.in(removed_topic_ids).delete unless removed_topic_ids.empty?

    added_topics = targets.reject { |topic| existing_topic_ids.includes?(topic.id) }

    added_topics.each do |topic|
      TopicReference::SaveOperation.create!(
        topic_id: topic.id,
        source_topic_id: source_topic_id,
        source_comment_id: source_comment_id
      )
    end

    added_topics
  end
end
