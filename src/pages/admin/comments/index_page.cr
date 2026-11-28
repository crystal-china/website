class Admin::Comments::IndexPage < AdminLayout
  PREVIEW_LENGTH = 80

  needs comments : Array(Comment)
  needs pages : Lucky::Paginator
  needs keyword : String
  needs login_name : String

  def page_title : String
    r(".page_title").t
  end

  def admin_content : Nil
    render_filters

    if comments.empty?
      para r(".no_comments").t, class: "app-panel m-0 px-6 py-10 text-center text-sm text-gray-500"
    else
      render_comments
    end

    mount Shared::Pagination, pages: pages
  end

  private def render_filters : Nil
    form(
      action: Admin::Comments::Index.path,
      method: "get",
      class: "mb-5 grid gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end"
    ) do
      div class: "form-field min-w-0" do
        label r(".keyword").t, for: "comments-keyword", class: "form-label"
        input(
          type: "search",
          id: "comments-keyword",
          name: "q",
          value: keyword,
          placeholder: r(".keyword_placeholder").t,
          class: "form-input"
        )
      end

      div class: "form-field min-w-0" do
        label r(".author").t, for: "comments-author", class: "form-label"

        div class: "relative" do
          input(
            type: "search",
            id: "comments-author",
            name: "login_name",
            value: login_name,
            placeholder: r("fields.login_name").t,
            autocomplete: "off",
            data_users_autocomplete_url: Htmx::Users::Autocomplete.path,
            class: "form-input"
          )
          div(
            hidden: true,
            class: "user-autocomplete-options absolute inset-x-0 top-full z-20 mt-1 max-h-56 overflow-y-auto rounded-xl border border-gray-200 bg-white py-1 shadow-lg"
          ) do
          end
        end
      end

      button r("common.search").t, type: "submit", class: "form-submit self-end"
    end
  end

  private def render_comments : Nil
    div class: "app-panel overflow-hidden" do
      div class: "overflow-x-auto" do
        render_comments_table
      end
    end
  end

  private def render_comments_table : Nil
    table class: "w-full border-collapse text-left text-sm" do
      render_table_header
      render_comment_rows
    end
  end

  private def render_table_header : Nil
    thead class: "bg-gray-50 text-xs font-semibold tracking-wide text-gray-600 uppercase" do
      tr do
        th r("fields.content").t, class: "px-5 py-3"
        th r(".author").t, class: "px-5 py-3"
        th r(".source").t, class: "px-5 py-3"
        th r(".published_at").t, class: "px-5 py-3 whitespace-nowrap"
        th r(".status").t, class: "px-5 py-3 whitespace-nowrap"
        th r(".actions").t, class: "px-5 py-3 text-right"
      end
    end
  end

  private def render_comment_rows : Nil
    tbody class: "divide-y divide-gray-200" do
      comments.each do |comment|
        render_comment_row(comment)
      end
    end
  end

  private def render_comment_row(comment : Comment) : Nil
    tr class: "hover:bg-gray-50" do
      td class: "max-w-sm px-5 py-4" do
        para comment_excerpt(comment), class: "m-0 line-clamp-2 break-words text-gray-800"
      end

      td class: "px-5 py-4" do
        mount Shared::UserName, user: comment.user
      end

      td class: "max-w-xs px-5 py-4" do
        render_source(comment.comment_section)
      end

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        local_time(
          comment.created_at,
          time_in_zone(comment.created_at).to_s("%Y-%m-%d")
        )
      end

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        text comment.withdrawn? ? r(".withdrawn").t : r(".published").t
      end

      td class: "px-5 py-4 text-right" do
        link(
          r(".locate").t,
          to: ::Comments::Show.with(id: comment.id),
          class: "form-secondary px-3 py-1.5 whitespace-nowrap"
        )
      end
    end
  end

  private def comment_excerpt(comment : Comment) : String
    content = comment.content.gsub(/\s+/, " ").strip

    content.size > PREVIEW_LENGTH ? "#{content[0, PREVIEW_LENGTH]}..." : content
  end

  private def render_source(comment_section : CommentSection) : Nil
    if (topic = comment_section.topic)
      span r("common.topic").t, class: "mb-1 block text-xs text-gray-500"
      link(
        topic.title,
        to: Forum::Show.with(id: topic.id),
        class: "line-clamp-2 break-words text-[#145591] no-underline hover:underline"
      )
    elsif (doc = comment_section.doc)
      title = DocNavigation.pages_by_path[doc.path_index]?.try(&.title) || doc.path_index

      span r("common.docs").t, class: "mb-1 block text-xs text-gray-500"
      a(
        title,
        href: doc.path_index,
        class: "line-clamp-2 break-words text-[#145591] no-underline hover:underline"
      )
    end
  end
end
