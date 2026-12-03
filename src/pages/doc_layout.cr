require "./main_layout"

abstract class DocLayout < MainLayout
  include MarkdownHelpers

  needs formatter : Tartrazine::Formatter
  needs doc : Doc
  needs view_count : Int32
  needs comment_section : CommentSection
  needs markdown_path : String
  needs markdown_source : String

  # 文档之间切换时只返回文档区域；普通访问和刷新仍输出完整页面。
  def render : Nil
    if context.request.headers["HX-Request-Type"]? == "partial"
      mount(
        Shared::PagePartials,
        seo: SEO.new(
          page_title: page_title,
          page_description: page_description,
          canonical_url: canonical_url
        )
      )

      render_document_layout
    else
      super
    end
  end

  def page_title : String
    DocNavigation.pages_by_path[current_path]?.try(&.title) || markdown_page_title
  end

  def page_description : String
    if (description = sub_title) && !description.empty?
      return "#{page_title}：#{description}。"
    end

    "#{page_title} - Crystal 中文文档。"
  end

  def sub_title : String?
    DocNavigation.pages_by_path[current_path]?.try(&.sub_title) || markdown_page_sub_title
  end

  private def render_body : Nil
    render_navbar_and_flash if paginated_doc?

    render_document_layout

    if current_user && paginated_doc?
      mount(
        Search::Dialog,
        scope: search_scope
      )
    end

    mount Shared::Common, page_title: page_title
  end

  # 侧栏、正文、上下篇导航和评论一起替换，避免保留上一份文档的内容。
  private def render_document_layout : Nil
    div id: "doc-content" do
      if paginated_doc?
        render_paginated_doc
      else
        render_standalone_doc
      end

      mount Comments::Dialog
    end
  end

  private def paginated_doc? : Bool
    DocNavigation.pages_by_path.has_key?(current_path)
  end

  private def search_scope : String
    "docs"
  end

  private def render_paginated_doc : Nil
    main class: "#{page_frame_classes} flex flex-col items-stretch lg:flex-row lg:items-start" do
      aside class: "w-full border-b border-gray-300 bg-[#F2F4F6] lg:w-80 lg:shrink-0 lg:self-stretch lg:border-r lg:border-b-0" do
        header id: "sidebar", class: "desktop-sidebar #{page_gutter_classes} py-2 lg:w-80" do
          mount Docs::Sidebar
        end
      end

      render_article_and_comments(
        section_class: "min-w-0 w-full flex-1 pt-6 #{page_gutter_classes} lg:pt-0 lg:pl-20",
        article_class: "w-full max-w-[90ch]",
        show_pager: true
      )
    end
  end

  private def render_standalone_doc : Nil
    main class: page_container_classes do
      render_article_and_comments(
        section_class: "w-full",
        article_class: "mx-auto w-full max-w-[90ch]",
        show_pager: false
      )
    end
  end

  private def render_article_and_comments(*, section_class : String, article_class : String, show_pager : Bool) : Nil
    section class: section_class do
      article class: article_class do
        render_page_header

        content

        if show_pager
          nav class: "mt-10", "aria-label": "文档分页" do
            mount Docs::PageNavigation
          end
        end

        div class: "mt-6 flex justify-end" do
          a(
            "在 GitHub 编辑此页",
            href: "https://github.com/crystal-china/website/edit/master/#{URI.encode_path(markdown_path)}",
            target: "_blank",
            rel: "noopener",
            class: "text-sm text-gray-500 underline decoration-dotted underline-offset-4 transition hover:text-sky-700 hover:decoration-solid"
          )
        end

        para class: "mt-8 mb-0 text-center text-gray-400" do
          text "欢迎在评论区留下你的见解、问题或建议"
        end

        section id: "form_with_comments", class: "mt-6" do
          # 只是一个占位符，会被 htmx 请求覆盖
          mount(
            ::Comments::Form,
            comment_section_id: comment_section.id
          )

          render_comments_placeholder(comment_section_id: comment_section.id)
        end
      end

      mount Footer
    end
  end

  private def render_page_header : Nil
    header class: "doc-page-header" do
      h1 class: "doc-page-title" do
        text page_title
      end

      if (msg = sub_title)
        para class: "doc-page-subtitle" do
          text msg
        end
      end

      div class: "doc-page-meta" do
        print_doc_info(doc)
        print_reactions(doc)
      end
    end
  end

  private def print_doc_info(doc) : Nil
    div class: "doc-page-meta-text" do
      local_time(
        doc.created_at,
        r("doc_layout.created_at").t(time: time_in_zone(doc.created_at))
      )

      if (modified_at = doc.content_updated_at)
        text " | "
        local_time(
          modified_at,
          r("doc_layout.updated_at").t(time: time_in_zone(modified_at))
        )
      end

      if view_count > 0
        text " | "
        text r("common.view_count").t(count: view_count)
      end

      text " | "
      mount(
        Shared::ScoreCard,
        id: "doc-#{doc.id}-score",
        score: doc.score,
        compact: true
      )
    end
  end

  private def print_reactions(doc) : Nil
    me = current_user

    selected_reaction_types =
      if me.nil?
        [] of String
      else
        ReactionQuery.new.user_id(me.id).doc_id(doc.id).map &.reaction_type
      end

    div class: "doc-page-reactions" do
      mount(
        Shared::ReactionButtons,
        reaction_counts_hash: Hash(String, Int32).from_json(doc.reaction_counts.to_json),
        doc_id: doc.id,
        selected_reaction_types: selected_reaction_types
      )
    end
  end
end
