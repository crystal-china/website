class Db::Fix::ContentRevisions < LuckyTask::Task
  summary "Save an initial snapshot for topics and comments without history (safe to rerun; stop writes first)"

  def call : Nil
    seed_missing_revisions(query: TopicQuery.new.with_soft_deleted)
    seed_missing_revisions(query: CommentQuery.new.with_soft_deleted)

    output.puts "Content history initialized"
  end

  private def seed_missing_revisions(*, query) : Nil
    last_id = 0_i64

    loop do
      records = query.id.gt(last_id).id.asc_order.limit(200).results

      break if records.empty?

      records.each do |record|
        next if ContentRevisionQuery.new.for_source(record).any?

        ::ContentRevisions.record(source: record, editor_id: record.user_id)
      end

      last_id = records.last.id
    end
  end
end
