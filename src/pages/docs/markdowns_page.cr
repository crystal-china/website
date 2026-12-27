class Docs::MarkdownsPage < DocLayout
  needs formatter : Tartrazine::Formatter
  needs doc : Doc
  needs view_count : Int32
  needs comment_section : CommentSection
  needs markdown_path : String
  needs markdown_source : String

  def content : Nil
    # 侧栏、正文、上下篇导航和评论一起替换，避免保留上一份文档的内容。
    div id: "doc-content" do
      render_document_layout do
        mount(
          Docs::Header,
          doc: doc,
          title: page_title,
          subtitle: sub_title,
          view_count: view_count
        )

        mount(
          Docs::Markdown,
          source: document_content[:body],
          cache_key: "#{markdown_path}:#{doc.content_digest}",
          formatter: formatter
        )

        render_page_navigation if show_document_navigation?
        render_edit_link
        render_comments
      end

      mount Comments::Dialog
    end
  end

  def page_title : String
    document_content[:metadata][:title] ||
      current_path.split("/").last.gsub(/[_-]/, " ").split.map(&.capitalize).join(" ")
  end

  private def sub_title : String?
    document_content[:metadata][:sub_title]
  end

  def page_description : String
    if (description = sub_title) && !description.empty?
      return r("doc_layout.full_description").t(title: page_title, description: description)
    end

    r("doc_layout.description").t(title: page_title)
  end

  private memoize def document_content : NamedTuple(
    metadata: NamedTuple(title: String?, sub_title: String?),
    body: String,
  )
    header, body = MarkdownHelpers.split_yml_header(source: markdown_source)

    metadata = if (navigation_page = DocNavigation.pages_by_path[current_path]?)
                 {title: navigation_page.title, sub_title: navigation_page.sub_title}
               else
                 MarkdownHelpers.parse_yml_header(header: header)
               end

    {metadata: metadata, body: body}
  end

  private def render_page_navigation : Nil
    nav class: "mt-10", "aria-label": r("doc_layout.pagination").t do
      mount Docs::PageNavigation
    end
  end

  private def render_edit_link : Nil
    repository_url = context.site_space.not_nil!.docs_repository_url || Space::DEFAULT_DOCS_REPOSITORY_URL
    return unless edit_url = DocRepository.edit_url(url: repository_url, markdown_path: markdown_path)

    div class: "mt-6 flex justify-end" do
      a(
        r("doc_layout.edit_on_github").t,
        href: edit_url,
        target: "_blank",
        rel: "noopener",
        class: "text-sm text-gray-500 underline decoration-dotted underline-offset-4 transition hover:text-sky-700 hover:decoration-solid"
      )
    end
  end

  private def render_comments : Nil
    para class: "mt-8 mb-0 text-center text-gray-400" do
      text r("doc_layout.comments_invitation").t
    end

    section id: "form_with_comments", class: "mt-6" do
      # 只是一个占位符，会被 htmx 请求覆盖
      mount(
        ::Comments::Form,
        comment_section_id: comment_section.id
      )

      mount(
        ::Comments::Placeholder,
        comment_section_id: comment_section.id
      )
    end
  end
end
