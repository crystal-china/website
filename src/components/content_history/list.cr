class ContentHistory::List < BaseComponent
  needs revisions : Array(ContentRevision)
  needs pages : Lucky::Paginator

  def render : Nil
    span class: "content-history-list block" do
      span r(".title").t, class: "block px-3 py-2 text-xs font-semibold text-gray-500"
      render_entries
      render_pagination
    end
  end

  private def render_entries : Nil
    if revisions.empty?
      span r(".empty").t, class: "block px-3 py-2 text-sm text-gray-500"
    else
      revisions.each do |revision|
        render_revision(revision: revision)
      end
    end
  end

  private def render_revision(*, revision : ContentRevision) : Nil
    open_history_preview_script = <<-HYPER
on htmx:after:swap(ctx)[ctx.response.raw.ok]
  add @hidden to the closest .edit-history-menu
  open #content-history-dialog
end
HYPER

    button(
      type: "button",
      class: "block w-full cursor-pointer rounded-md border-0 bg-transparent px-3 py-2 text-left hover:bg-gray-100",
      hx_get: ContentHistory::Show.with(id: revision.id).path,
      hx_target: "#content-history-preview",
      hx_swap: "innerHTML show:none",
      hx_push_url: "false",
      hx_disable: "this",
      script: open_history_preview_script
    ) do
      mount ContentHistory::VersionLabel, revision: revision
      local_time revision.created_at, time_in_zone(revision.created_at).to_s("%Y-%m-%d %H:%M:%S"), class: "block text-xs text-gray-500"
    end
  end

  private def render_pagination : Nil
    return if pages.total <= 1

    span class: "mt-2 flex items-center justify-between gap-2 border-t border-gray-100 px-3 pt-2" do
      render_page_link(label: r("common.previous_page").t, path: pages.path_to_previous)
      span r("common.page_number").t(page: pages.page.to_s, total: pages.total.to_s), class: "text-xs text-gray-500"
      render_page_link(label: r("common.next_page").t, path: pages.path_to_next)
    end
  end

  private def render_page_link(*, label : String, path : String?) : Nil
    if path
      button label, type: "button", class: "cursor-pointer border-0 bg-transparent p-0 text-xs text-sky-700", hx_get: path, hx_target: "closest .content-history-list", hx_swap: "outerHTML show:none", hx_push_url: "false"
    else
      span label, class: "text-xs text-gray-300"
    end
  end
end
