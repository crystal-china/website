require "./main_layout"

abstract class ForumLayout < MainLayout
  abstract def forum_content : Nil

  # 列表和详情共用社区区域；普通访问仍由 MainLayout 输出完整页面。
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

  def content : Nil
    section id: "forum-content", class: "#{page_container_classes} page-content" do
      forum_content
    end
  end

  private def current_node : Node?
    nil
  end

  private def render_right_sidebar(&) : Nil
    aside class: "absolute top-0 left-full ml-6 hidden w-56 min-[100rem]:block" do
      div class: "desktop-sidebar w-56 space-y-4" do
        render_author_card
        yield
      end
    end
  end

  private def render_author_card : Nil
  end

  private def search_scope : String?
    "topics"
  end
end
