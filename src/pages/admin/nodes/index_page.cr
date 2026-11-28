class Admin::Nodes::IndexPage < AdminLayout
  needs nodes : Array(Node)

  def page_title : String
    r("common.nodes").t
  end

  def admin_content : Nil
    render_new_node_link
    render_nodes
  end

  private def render_new_node_link : Nil
    div class: "mb-4 flex justify-end" do
      link(
        r("common.new_node").t,
        to: Admin::Nodes::New,
        class: "form-submit"
      )
    end
  end

  private def render_nodes : Nil
    div class: "app-panel overflow-hidden" do
      div class: "overflow-x-auto" do
        render_nodes_table
      end
    end
  end

  private def render_nodes_table : Nil
    table class: "w-full border-collapse text-left text-sm" do
      render_nodes_header
      render_node_rows
    end
  end

  private def render_nodes_header : Nil
    thead class: "bg-gray-50 text-xs font-semibold tracking-wide text-gray-600 uppercase" do
      tr do
        th r("common.node").t, class: "px-5 py-3"
        th r("fields.slug").t, class: "px-5 py-3"
        th r("fields.summary").t, class: "px-5 py-3"
        th r(".topics_count").t, class: "px-5 py-3 text-right"
        th r(".order").t, class: "px-5 py-3 text-right"
        th r(".actions").t, class: "px-5 py-3 text-right"
      end
    end
  end

  private def render_node_rows : Nil
    tbody class: "divide-y divide-gray-200" do
      nodes.each do |node|
        render_node_row(node)
      end
    end
  end

  private def render_node_row(node : Node) : Nil
    tr class: "hover:bg-gray-50" do
      td class: "px-5 py-4" do
        link(
          node.name,
          to: Forum::Index.with(node: node.slug),
          class: "inline-flex items-center rounded border-x-2 bg-gray-100 px-2 py-0.5 font-medium text-gray-600 no-underline hover:bg-gray-200",
          style: "border-color: #{node.color}"
        )
      end
      td node.slug, class: "px-5 py-4 font-mono text-xs text-gray-600"
      td node.summary, class: "max-w-md px-5 py-4 text-gray-600"
      td node.topics_count.to_s, class: "px-5 py-4 text-right tabular-nums text-gray-700"
      td node.position.to_s, class: "px-5 py-4 text-right tabular-nums text-gray-700"
      td class: "px-5 py-4 text-right" do
        render_node_actions(node)
      end
    end
  end

  private def render_node_actions(node : Node) : Nil
    div class: "flex items-center justify-end gap-1" do
      link(
        to: Admin::Nodes::Edit.with(id: node.id),
        title: r("common.edit").t,
        class: "icon-action-button"
      ) do
        img(
          src: asset("svgs/notifications/edit.svg"),
          alt: r("common.edit").t,
          class: "icon-action-image"
        )
      end

      button(
        type: "button",
        title: r("common.delete").t,
        class: "icon-action-button icon-action-danger",
        hx_delete: Admin::Nodes::Delete.with(id: node.id).path,
        hx_confirm: r(".confirm_delete").t,
        hx_target: "body",
        hx_swap: "innerHTML show:none",
        hx_push_url: "false",
        hx_disable: "this"
      ) do
        img(
          src: asset("svgs/notifications/delete.svg"),
          alt: r("common.delete").t,
          class: "icon-action-image"
        )
      end
    end
  end
end
