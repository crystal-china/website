abstract class ContentHistoryAction < BrowserAction
  before prevent_history_caching

  private def prevent_history_caching
    context.response.headers["Cache-Control"] = "no-store"

    continue
  end

  # 内容本身仍可见时，才允许作者或管理员读取它的历史。
  private def history_author_id(*, topic_id : Int64?, comment_id : Int64?) : Int64
    if topic_id
      TopicQuery.find(topic_id).user_id
    else
      CommentQuery.new.id(comment_id.not_nil!).publicly_visible_comments.withdrawn(false).first.user_id
    end
  end

  private def can_view_history?(*, author_id : Int64) : Bool
    current_user.admin? || current_user.id == author_id
  end
end
