class ContentHistory::Preview < BaseComponent
  needs revision : ContentRevision
  needs formatter : Tartrazine::Formatter
  needs show_diff : Bool = false
  needs previous_version_content : String? = nil

  def render : Nil
    div class: "mb-5 flex flex-wrap items-center justify-between gap-3" do
      para class: "m-0 flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-gray-500" do
        mount ContentHistory::VersionLabel, revision: revision
        local_time revision.created_at, time_in_zone(revision.created_at).to_s("%Y-%m-%d %H:%M:%S")
      end

      if previous_version_content
        button(
          show_diff? ? r(".preview_version").t : r(".compare_previous").t,
          type: "button",
          class: "action-button action-button-neutral cursor-pointer",
          hx_get: ContentHistory::Show.with(id: revision.id, show_diff: !show_diff?).path,
          hx_target: "#content-history-preview",
          hx_swap: "innerHTML show:none",
          hx_push_url: "false",
          hx_disable: "this"
        )
      else
        span r(".initial_version").t, class: "text-sm text-gray-500"
      end
    end

    if (title = revision.title)
      h2 title, class: "mb-5 text-2xl font-semibold break-words text-gray-900"
    end

    if show_diff? && (previous = previous_version_content)
      mount ContentHistory::Diff, previous: previous, current: revision.content
    else
      div class: "prose-neutral max-w-none prose text-base leading-7 break-words" do
        raw user_markdown(revision.content, formatter: formatter)
      end
    end
  end
end
