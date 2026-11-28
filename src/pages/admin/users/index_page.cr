class Admin::Users::IndexPage < AdminLayout
  needs users : Array(User)
  needs pages : Lucky::Paginator
  needs keyword : String

  def page_title : String
    r("common.users").t
  end

  def admin_content : Nil
    render_search_form

    if users.empty?
      para r(".no_users").t, class: "app-panel m-0 px-6 py-10 text-center text-sm text-gray-500"
    else
      render_users
    end

    mount Shared::Pagination, pages: pages
  end

  private def render_search_form : Nil
    form(
      action: Admin::Users::Index.path,
      method: "get",
      class: "mb-5 flex flex-col gap-3 sm:flex-row sm:items-end"
    ) do
      div class: "form-field w-full sm:max-w-md" do
        label r(".keyword").t, for: "users-keyword", class: "form-label"
        input(
          type: "search",
          id: "users-keyword",
          name: "q",
          value: keyword,
          placeholder: r(".keyword_placeholder").t,
          class: "form-input"
        )
      end

      button r("common.search").t, type: "submit", class: "form-submit"
    end
  end

  private def render_users : Nil
    div class: "app-panel overflow-hidden" do
      div class: "overflow-x-auto" do
        render_users_table
      end
    end
  end

  private def render_users_table : Nil
    table class: "w-full border-collapse text-left text-sm" do
      render_users_header
      render_user_rows
    end
  end

  private def render_users_header : Nil
    thead class: "bg-gray-50 text-xs font-semibold tracking-wide text-gray-600 uppercase" do
      tr do
        th r("common.users").t, class: "px-5 py-3"
        th r("fields.email").t, class: "px-5 py-3"
        th r(".registered_at").t, class: "px-5 py-3 whitespace-nowrap"
        th r("common.last_active").t, class: "px-5 py-3 whitespace-nowrap"
        th r(".actions").t, class: "px-5 py-3 text-right"
      end
    end
  end

  private def render_user_rows : Nil
    tbody class: "divide-y divide-gray-200" do
      users.each do |user|
        mount Admin::Users::Row, user: user
      end
    end
  end
end
