@[Rosetta::Translatable::Config(prefix: "forum.index_page")]
class Forum::ListHeader < BaseComponent
  needs node : Node? = nil
  needs followed_topics : Bool = false
  needs only_show_unread : Bool = false
  needs order_by : String = "desc"
  needs only_show_unanswered : Bool = false

  def self.page_title(node : Node?) : String
    node.try { |current_node| Rosetta.find("forum.index_page.node_title").t(name: current_node.name) } || Rosetta.find("common.community").t
  end

  def render : Nil
    current_node = node
    heading = current_node.try(&.name) || r("common.community").t
    description = current_node.try(&.summary) || r(".description").t

    header id: "forum-list-header", class: "mb-8 flex flex-wrap items-center justify-between gap-4" do
      div do
        h1 heading, class: "m-0 text-3xl font-semibold tracking-tight text-gray-900"
        para description, class: "mt-2 mb-0 text-sm text-gray-600"
      end

      div class: "flex flex-1 flex-wrap items-center gap-3" do
        div(
          class: "flex flex-1 flex-wrap items-center gap-3",
          "hx-target:inherited": "#forum-content",
          "hx-swap:inherited": "outerHTML show:top showTarget:body",
          "hx-sync:inherited": "#forum-content:replace"
        ) do
          render_filters
          render_sort_selector
        end

        if current_user
          link(
            r("common.new_topic").t,
            to: Forum::New,
            class: "form-submit"
          )
        end
      end
    end
  end

  private def render_filters : Nil
    form(
      action: Forum::Index.path,
      method: "get",
      hx_get: Forum::Index.path,
      hx_trigger: "change",
      hx_push_url: "true",
      class: "mx-auto flex flex-wrap items-center gap-x-4 gap-y-2"
    ) do
      if (current_node = node)
        input type: "hidden", name: "node", value: current_node.slug
      end

      input type: "hidden", name: "order_by", value: order_by

      if current_user
        render_filter(name: "following", label_text: r(".following").t, checked: followed_topics?)
        render_filter(name: "only_show_unread", label_text: r(".only_unread").t, checked: only_show_unread?)
      end

      render_filter(name: "only_show_unanswered", label_text: r(".only_unanswered").t, checked: only_show_unanswered?)
    end
  end

  private def render_filter(*, name : String, label_text : String, checked : Bool) : Nil
    options = {
      type:  "checkbox",
      name:  name,
      value: "true",
      class: "h-4 w-4 shrink-0 cursor-pointer accent-sky-700",
    }
    options = options.merge(checked: "") if checked

    label class: "inline-flex cursor-pointer items-center gap-2 py-2 text-sm whitespace-nowrap text-gray-600 hover:text-gray-900" do
      input options
      text label_text
    end
  end

  private def render_sort_selector : Nil
    paths = {"desc", "score", "asc"}.to_h do |order|
      path = Forum::Index.with(
        node: node.try(&.slug),
        following: followed_topics?,
        only_show_unread: only_show_unread?,
        only_show_unanswered: only_show_unanswered?,
        order_by: order
      ).path

      {order, path}
    end

    mount Shared::SortSelector, id: "forum-topic-sort", paths: paths, order_by: order_by
  end
end
