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
        table class: "w-full border-collapse text-left text-sm" do
          thead class: "bg-gray-50 text-xs font-semibold tracking-wide text-gray-600 uppercase" do
            tr do
              th r("common.users").t, class: "px-5 py-3"
              th r("fields.email").t, class: "px-5 py-3"
              th r(".registered_at").t, class: "px-5 py-3 whitespace-nowrap"
              th r("common.last_active").t, class: "px-5 py-3 whitespace-nowrap"
              th r(".actions").t, class: "px-5 py-3 text-right"
            end
          end

          tbody class: "divide-y divide-gray-200" do
            users.each do |user|
              render_user_row(user)
            end
          end
        end
      end
    end
  end

  private def render_user_row(user : User) : Nil
    tr class: "hover:bg-gray-50" do
      td class: "px-5 py-4" do
        mount Shared::UserName, user: user
      end

      td user.email, class: "max-w-xs px-5 py-4 break-all text-gray-600"

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        local_time(
          user.created_at,
          time_in_zone(user.created_at).to_s("%Y-%m-%d")
        )
      end

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        if !user.hide_online_status? && (last_active_at = user.last_active_at)
          local_time(last_active_at, relative_time(last_active_at))
        else
          text "-"
        end
      end

      td class: "px-5 py-4 text-right" do
        div class: "flex items-center justify-end gap-1 whitespace-nowrap" do
          link(
            to: ::Users::Edit.with(id: user.id),
            title: r("common.edit").t,
            class: "icon-action-button"
          ) do
            img(
              src: asset("svgs/notifications/edit.svg"),
              alt: r("common.edit").t,
              class: "icon-action-image"
            )
          end
          link(
            r("common.account_history").t,
            to: UserAudits::Index.with(user_id: user.id),
            class: "form-secondary px-3 py-1.5"
          )
        end
      end
    end
  end
end
