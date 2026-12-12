class Forum::LatestTopics < BaseComponent
  needs topics : Array(Topic)
  needs node : Node? = nil
  needs filters : Forum::Filters

  def render : Nil
    return if topics.empty?

    section id: "forum-latest-topics", class: "app-panel px-4 py-3" do
      h2 r(".title").t, class: "m-0 mb-2 text-sm font-semibold text-gray-900"

      ul class: "m-0 list-none divide-y divide-gray-100 p-0" do
        topics.each do |topic|
          render_topic(topic: topic)
        end
      end
    end
  end

  private def render_topic(*, topic : Topic) : Nil
    li class: "py-1.5" do
      a(
        topic.title,
        title: topic.title,
        href: filters.topic_path(id: topic.id, node: node.try(&.slug)),
        hx_target: "#forum-content",
        hx_swap: "outerHTML show:top showTarget:body",
        hx_sync: "#forum-content:replace",
        class: "block truncate text-sm leading-6 text-[#145591] no-underline hover:underline"
      )
    end
  end
end
