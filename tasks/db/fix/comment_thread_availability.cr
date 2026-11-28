class Db::Fix::CommentSectionAvailability < LuckyTask::Task
  include Db::CommentSectionHelpers

  summary "Rebuild comment section availability (safe to rerun; stop writes first)"

  def call : Nil
    AppDatabase.transaction do
      rebuild_comment_section_availability
    end

    puts "Comment section availability rebuilt"
  end

  private def execute(sql : String) : Nil
    AppDatabase.exec(sql)
  end
end
