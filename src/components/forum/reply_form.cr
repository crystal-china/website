@[Rosetta::Translatable::Config(prefix: "forum.show_page")]
class Forum::ReplyForm < BaseComponent
  needs topic : Topic
  needs comment_section_id : Int64

  def render : Nil
    div id: "topic-#{topic.id}-reply-form" do
      if (closed_at = topic.closed_at)
        para(
          data_topic_closed: "",
          class: "m-0 rounded-xl bg-gray-100 px-5 py-4 text-sm text-gray-600"
        ) do
          text r(".closed_notice").t
          text " "
          local_time(closed_at, r(".closed_at").t(time: relative_time(closed_at)))
        end
      else
        mount(
          Comments::Form,
          comment_section_id: comment_section_id
        )
      end
    end
  end
end
