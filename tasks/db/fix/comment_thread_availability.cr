class Db::Fix::CommentThreadAvailability < LuckyTask::Task
  include Db::CommentThreadHelpers

  summary "Rebuild comment thread availability (safe to rerun; stop writes first)"

  def call : Nil
    AppDatabase.transaction do
      rebuild_comment_thread_availability
    end

    puts "Comment thread availability rebuilt"
  end

  private def execute(sql : String) : Nil
    AppDatabase.exec(sql)
  end
end
