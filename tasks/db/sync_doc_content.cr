class Db::SyncDocContent < LuckyTask::Task
  summary "Sync public/markdowns/*.md into docs for full-text search"

  def call : Nil
    files = Dir["public/markdowns/**/*.md"].sort

    unless File.file?("public/markdowns/navigation.yml") && files.present?
      raise "Markdown directory is incomplete; refusing to mark documents missing"
    end

    DocNavigation.load
    present_paths = Set(String).new

    files.each do |file|
      relative_path = Path[file].relative_to(Path["public/markdowns"]).to_s.rchop(".md")
      path_index = "/docs/#{relative_path}"
      doc = DocContent.sync(path_index, File.read(file))
      source_title = DocNavigation.pages_by_path[path_index]?.try(&.title) || path_index
      # 导航标题可能单独修改；正文未变时也要同步来源标题。
      # 保留原来的 updated_at。
      AppDatabase.exec(<<-SQL, source_title, doc.id)
        UPDATE comment_sections
        SET source_title = $1
        WHERE doc_id = $2 AND source_title IS DISTINCT FROM $1
        SQL
      present_paths.add(path_index)
    end

    puts "Synced #{files.size} Markdown documents"

    missing_paths = [] of String
    DocQuery.new.each do |doc|
      next if present_paths.includes?(doc.path_index)

      SaveDoc.update!(doc, content: nil) unless doc.content.nil?
      missing_paths << doc.path_index
    end

    unless missing_paths.empty?
      puts "Docs without Markdown source:"
      missing_paths.each { |path| puts "  #{path}" }
    end
  end
end
