require "./main_layout"

abstract class DocLayout < MainLayout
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

      content
    else
      super
    end
  end

  private def render_body : Nil
    render_navbar_and_flash if show_document_navigation?

    content

    if current_user && show_document_navigation?
      mount(
        Search::Dialog,
        scope: search_scope
      )
    end

    mount Shared::Common, page_title: page_title
  end

  # 页面内容及元信息由具体子页面实现。
  abstract def page_title : String
  abstract def page_description : String
  abstract def content : Nil

  private def render_document_layout(&) : Nil
    show_navigation = show_document_navigation?
    main_class = if show_navigation
                   "#{page_frame_classes} flex flex-col items-stretch lg:flex-row lg:items-start"
                 else
                   page_container_classes
                 end
    section_class = if show_navigation
                      "min-w-0 w-full flex-1 pt-6 #{page_gutter_classes} lg:pt-0 lg:pl-20"
                    else
                      "w-full"
                    end
    article_class = show_navigation ? "w-full max-w-[90ch]" : "mx-auto w-full max-w-[90ch]"

    main class: main_class do
      render_sidebar if show_navigation

      section class: section_class do
        article class: article_class do
          yield
        end

        mount Footer
      end
    end
  end

  private def show_document_navigation? : Bool
    DocNavigation.pages_by_path.has_key?(current_path)
  end

  private def render_sidebar : Nil
    aside class: "w-full border-b border-gray-300 bg-[#F2F4F6] lg:w-80 lg:shrink-0 lg:self-stretch lg:border-r lg:border-b-0" do
      header id: "sidebar", class: "desktop-sidebar #{page_gutter_classes} py-2 lg:w-80" do
        mount Docs::Sidebar
      end
    end
  end

  private def search_scope : String
    "docs"
  end
end
