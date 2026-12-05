class Forum::Delete < BrowserAction
  delete "/forum/:id" do
    topic = TopicQuery.find(id)
    me = current_user

    return head 403 unless me.admin? || topic.user_id == me.id

    return head 409 unless me.admin? || topic.replies_count.zero?

    DeleteTopic.delete!(topic, actor_id: me.id)
    flash.success = r(".topic_deleted").t

    if context.request.headers["HX-Request"]?
      flash.keep
      context.response.headers["HX-Location"] = {
        path:   Forum::Index.path,
        target: "#forum-content",
        swap:   "outerHTML show:top showTarget:body",
      }.to_json
      head 200
    else
      redirect Forum::Index
    end
  end
end
