@[Rosetta::Translatable::Config(prefix: "forum.index_page")]
class Forum::LastReply < BaseComponent
  needs topic_list_item : TopicListItem

  def render : Nil
    user = topic_list_item.last_reply_user

    return if user.nil?

    span class: "inline-flex flex-wrap items-center gap-x-1" do
      text r(".last_reply").t
      mount(
        Shared::UserName,
        user: user,
        show_login_name: false
      )
      local_time(
        topic_list_item.last_active_at,
        r(".replied_at").t(time: relative_time(topic_list_item.last_active_at))
      )
    end
  end
end
