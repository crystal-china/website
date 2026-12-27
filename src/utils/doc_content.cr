require "digest/md5"

module DocContent
  include Rosetta::Translatable

  class IncompleteDirectoryError < Exception
  end

  def self.sync_all : NamedTuple(synced_count: Int32, missing_paths: Array(String))
    files = Dir[MarkdownFile::ROOT.join("**/*.md").to_s].sort

    unless File.file?(DocNavigation::CONFIG_PATH) && files.present?
      raise IncompleteDirectoryError.new(r(".incomplete_directory").t)
    end

    DocNavigation.load
    present_paths = Set(String).new

    files.each do |file|
      relative_path = Path[file].relative_to(MarkdownFile::ROOT).to_s.rchop(".md")
      path_index = "/docs/#{relative_path}"
      doc = sync(path_index, File.read(file))
      source_title = DocNavigation.pages_by_path[path_index]?.try(&.title) || path_index
      # 导航标题可能单独修改；正文未变时也更新来源标题，保留 updated_at。
      AppDatabase.exec(<<-SQL, source_title, doc.id)
        UPDATE comment_sections
        SET source_title = $1
        WHERE doc_id = $2 AND source_title IS DISTINCT FROM $1
        SQL
      present_paths.add(path_index)
    end

    missing_paths = [] of String
    DocQuery.new.each do |doc|
      next if present_paths.includes?(doc.path_index)

      SaveDoc.update!(doc, content: nil) unless doc.content.nil?
      missing_paths << doc.path_index
    end

    {synced_count: files.size, missing_paths: missing_paths}
  end

  def self.sync(path_index : String, source : String, updated_at : Time = Time.utc) : Doc
    if doc = DocQuery.new.path_index(path_index).first?
      sync(
        doc,
        source,
        updated_at
      )
    else
      SaveDoc.create!(
        path_index: path_index,
        content: source,
        content_digest: Digest::MD5.hexdigest(source),
        content_updated_at: updated_at
      )
    end
  rescue error : PQ::PQError
    raise error unless error.field_message(:constraint) == "docs_path_index_index"

    sync(
      DocQuery.new.path_index(path_index).first,
      source,
      updated_at
    )
  end

  def self.sync(doc : Doc, source : String, updated_at : Time = Time.utc) : Doc
    digest = Digest::MD5.hexdigest(source)
    return doc if doc.content_digest == digest && doc.content == source

    SaveDoc.update!(
      doc,
      content: source,
      content_digest: digest,
      content_updated_at: doc.content_digest == digest ? doc.content_updated_at : updated_at
    )
  end
end
