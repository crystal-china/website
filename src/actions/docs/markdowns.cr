class Docs::Markdowns < DocAction
  include ViewCounting

  get "/docs/*:requested_path" do
    return redirect(to: Docs::Markdowns.with(requested_path: "index")) if requested_path.nil?

    markdown_path = MarkdownFile.resolve(requested_path)
    # 使用 Errors::Show 默认 404 页面
    raise Lucky::RouteNotFoundError.new(context) unless current_path == "/docs/#{requested_path}"

    if requested_path == "index"
      missing_files = [] of String
      missing_files << DocNavigation::CONFIG_PATH unless File.file?(DocNavigation::CONFIG_PATH)
      missing_files << "public/markdowns/index.md" if markdown_path.nil?

      return html Docs::SetupPage, missing_files: missing_files unless missing_files.empty?
    end

    raise Lucky::RouteNotFoundError.new(context) if markdown_path.nil?

    DocNavigation.load

    markdown_source = File.read(markdown_path)
    doc = DocContent.sync(current_path, markdown_source)
    comment_section = CommentSectionQuery.new.doc_id(doc.id).first

    view_count = record_view(doc)

    html(
      Docs::MarkdownsPage,
      doc: doc,
      view_count: view_count,
      comment_section: comment_section,
      markdown_path: markdown_path,
      markdown_source: markdown_source
    )
  end
end
