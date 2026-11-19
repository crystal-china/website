class Admin::Topics::IndexPage < AdminLayout
  needs topics : Array(Topic)
  needs nodes : Array(Node)
  needs pages : Lucky::Paginator
  needs keyword : String
  needs login_name : String
  needs node_id : Int64?

  def page_title : String
    r(".page_title").t
  end

  def admin_content : Nil
    render_filters

    if topics.empty?
      para r(".no_topics").t, class: "app-panel m-0 px-6 py-10 text-center text-sm text-gray-500"
    else
      render_topics
    end

    mount Shared::Pagination, pages: pages
  end

  private def render_filters : Nil
    form(
      action: Admin::Topics::Index.path,
      method: "get",
      class: "mb-5 grid gap-3 sm:grid-cols-2 xl:grid-cols-[minmax(0,1fr)_14rem_10rem_auto] xl:items-end"
    ) do
      div class: "form-field min-w-0" do
        label r(".keyword").t, for: "topics-keyword", class: "form-label"
        input(
          type: "search",
          id: "topics-keyword",
          name: "q",
          value: keyword,
          placeholder: r(".keyword_placeholder").t,
          class: "form-input"
        )
      end

      div class: "form-field min-w-0" do
        label r(".author").t, for: "topics-author", class: "form-label"

        div class: "relative" do
          input(
            type: "search",
            id: "topics-author",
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

      div class: "form-field min-w-0" do
        label r("common.node").t, for: "topics-node", class: "form-label"
        select_tag(id: "topics-node", name: "node_id", class: "form-input") do
          option r(".all_nodes").t, value: ""

          nodes.each do |node|
            option(
              node.name,
              value: node.id.to_s,
              attrs: node.id == node_id ? [:selected] : [] of Symbol
            )
          end
        end
      end

      button r("common.search").t, type: "submit", class: "form-submit self-end"
    end
  end

  private def render_topics : Nil
    div class: "app-panel overflow-hidden" do
      div class: "overflow-x-auto" do
        table class: "w-full border-collapse text-left text-sm" do
          thead class: "bg-gray-50 text-xs font-semibold tracking-wide text-gray-600 uppercase" do
            tr do
              th r("fields.title").t, class: "px-5 py-3"
              th r(".author").t, class: "px-5 py-3"
              th r("common.node").t, class: "px-5 py-3"
              th r(".published_at").t, class: "px-5 py-3 whitespace-nowrap"
              th r(".replies_count").t, class: "px-5 py-3 text-right whitespace-nowrap"
              th r("fields.view_count").t, class: "px-5 py-3 text-right whitespace-nowrap"
              th r(".status").t, class: "px-5 py-3 whitespace-nowrap"
              th r(".actions").t, class: "px-5 py-3 text-right"
            end
          end

          tbody class: "divide-y divide-gray-200" do
            topics.each do |topic|
              render_topic_row(topic)
            end
          end
        end
      end
    end
  end

  private def render_topic_row(topic : Topic) : Nil
    tr class: "hover:bg-gray-50" do
      td class: "max-w-sm px-5 py-4" do
        link(
          topic.title,
          to: Forum::Show.with(id: topic.id),
          class: "line-clamp-2 break-words font-medium text-[#145591] no-underline hover:underline"
        )
      end

      td class: "px-5 py-4" do
        mount Shared::UserName, user: topic.user
      end

      td topic.node.name, class: "px-5 py-4 text-gray-600"

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        local_time(
          topic.created_at,
          time_in_zone(topic.created_at).to_s("%Y-%m-%d")
        )
      end

      td topic.replies_count.to_s, class: "px-5 py-4 text-right text-gray-600 tabular-nums"
      td topic.view_count.to_s, class: "px-5 py-4 text-right text-gray-600 tabular-nums"

      td class: "px-5 py-4 whitespace-nowrap text-gray-600" do
        span id: "topic-#{topic.id}-status" do
          text topic.closed? ? r(".closed").t : r("common.open").t
        end
      end

      td class: "px-5 py-4 text-right" do
        div class: "flex justify-end gap-2 whitespace-nowrap" do
          mount Forum::StatusButton, topic: topic

          link(
            r("common.edit").t,
            to: Forum::Edit.with(id: topic.id),
            class: "form-secondary px-3 py-1.5"
          )
          button(
            r("common.delete").t,
            type: "button",
            class: "form-secondary px-3 py-1.5 text-red-700",
            hx_delete: Admin::Topics::Delete.with(
              id: topic.id,
              q: keyword.presence,
              login_name: login_name.presence,
              node_id: node_id
            ).path,
            hx_confirm: r("forum.show_page.confirm_delete").t,
            hx_target: "body",
            hx_swap: "innerHTML show:none",
            hx_disable: "this"
          )
        end
      end
    end
  end
end
