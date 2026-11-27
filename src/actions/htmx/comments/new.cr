class Htmx::Comments::New < CommentAction
  param order_by : String?
  param id : Int64

  get "/htmx/comments/new" do
    me = current_user
    return head 401 if me.nil?

    comment = CommentQuery.new.id(id).first?

    return head 404 if comment.nil?
    return head 404 unless comment_available?(comment)
    return topic_closed_response if CommentThreadQuery.new.id(comment.comment_thread_id).belongs_to_closed_topic?

    # target_comment_id 用于确定提交成功后替换哪个线程：顶级评论用自身 ID，子评论用所属根 ID。
    target_comment_id = comment.root_id || comment.id

    component(
      ::Comments::Form,
      html_id: "comment",
      order_by: order_by,
      comment_id: comment.id,
      target_comment_id: target_comment_id
    )
  end
end
