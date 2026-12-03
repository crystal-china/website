class ContentHistory::Preview < BaseComponent
  needs revision : ContentRevision
  needs formatter : Tartrazine::Formatter

  def render : Nil
    para class: "mb-5 flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-gray-500" do
      mount ContentHistory::VersionLabel, revision: revision
      local_time revision.created_at, time_in_zone(revision.created_at).to_s("%Y-%m-%d %H:%M:%S")
    end

    if (title = revision.title)
      h2 title, class: "mb-5 text-2xl font-semibold break-words text-gray-900"
    end

    div class: "prose-neutral max-w-none prose text-base leading-7 break-words" do
      raw user_markdown(revision.content)
    end
  end
end
