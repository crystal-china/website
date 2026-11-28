class Db::Rebuild::TopicReferences < LuckyTask::Task
  summary "Rebuild topic reference links and relationships without sending notifications (stop the server first)"

  def call : Nil
    rebuild(TopicQuery.new.with_soft_deleted)
    rebuild(CommentQuery.new.with_soft_deleted.preload_comment_section)
  end

  private def rebuild(query) : Nil
    last_id = 0_i64

    loop do
      records = query.id.gt(last_id).id.asc_order.limit(200).results

      break if records.empty?

      records.each do |record|
        rendered = UserMarkdown.render(record.content)

        AppDatabase.transaction do
          query.id(record.id).update(content_html: rendered[:html], updated_at: record.updated_at)
          ::TopicReferences.sync(record, rendered[:referenced_topic_ids])
        end
      end

      last_id = records.last.id
    end
  end
end
