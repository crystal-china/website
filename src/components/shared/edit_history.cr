class Shared::EditHistory < BaseComponent
  needs record : Topic | Comment
  needs label : String

  def render : Nil
    case source = record
    when Topic
      render_history(source: source, path: ContentHistory::Index.with(topic_id: source.id).path, kind: "topic")
    when Comment
      render_history(source: source, path: ContentHistory::Index.with(comment_id: source.id).path, kind: "comment")
    end
  end

  private def render_history(*, source, path : String, kind : String) : Nil
    edited_at = source.edited_at

    return unless edited_at

    me = current_user

    available = !source.soft_deleted? && (!source.is_a?(Comment) || !source.withdrawn?)

    unless available && me && (me.admin? || me.id == source.user_id)
      local_time edited_at, label, class: "text-gray-500"

      return
    end

    menu_id = "#{kind}-#{source.id}-edit-history"

    close_history_menu_script = <<-HYPER
on click from elsewhere
  add @hidden to ##{menu_id}
end
on keydown[event.key is "Escape"]
  halt the event
  add @hidden to ##{menu_id}
end
HYPER

    span class: "relative inline-block", script: close_history_menu_script do
      button(
        type: "button",
        class: "cursor-pointer border-0 bg-transparent p-0 text-inherit underline decoration-dotted underline-offset-2 hover:text-sky-700",
        hx_get: path,
        hx_target: "##{menu_id}",
        hx_swap: "innerHTML show:none",
        hx_push_url: "false",
        hx_disable: "this",
        script: "on click toggle @hidden on ##{menu_id}"
      ) do
        local_time edited_at, label
      end

      span(
        id: menu_id,
        hidden: true,
        class: "edit-history-menu absolute top-full right-0 z-50 mt-2 block max-h-80 w-72 overflow-y-auto rounded-lg border border-gray-200 bg-white p-2 text-left text-sm leading-5 text-gray-700 shadow-lg"
      ) do
        span r("content_history.list.loading").t, class: "block p-3 text-gray-500"
      end
    end
  end
end
