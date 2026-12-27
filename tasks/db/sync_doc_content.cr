class Db::SyncDocContent < LuckyTask::Task
  summary "Sync public/markdowns/*.md into docs for full-text search"

  def call : Nil
    result = DocContent.sync_all
    puts "Synced #{result[:synced_count]} Markdown documents"

    unless result[:missing_paths].empty?
      puts "Docs without Markdown source:"
      result[:missing_paths].each { |path| puts "  #{path}" }
    end
  end
end
