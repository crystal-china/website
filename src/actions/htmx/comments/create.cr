# 给主题或文档的 CommentSection 新建顶级评论，成功后刷新主评论区。
class Htmx::Comments::Create < CommentAction
  param content : String = ""
  param order_by : String = "desc"
  param comment_section_id : Int64?

  post "/htmx/comments" do
    me = current_user

    return head 401 if me.nil?
    return head 400 if content.blank?

    section_id = comment_section_id

    return head 400 if section_id.nil?

    comment_section = CommentSectionQuery.find(section_id)
    comment = CreateRootComment.run(
      user_id: me.id,
      comment_section: comment_section,
      content: content
    ) do |operation, created_comment|
      if (reason = operation.rejection_reason)
        return head 404 if reason.target_unavailable?
        return topic_closed_response if reason.topic_closed?
      end

      return head 500 if created_comment.nil?

      created_comment
    end

    pagination = comments_pagination(comment_section_id: section_id, order_by: order_by)

    if (topic_id = comment_section.topic_id)
      topic = TopicQuery.find(topic_id)
    end

    context.response.headers["X-Draft-Saved"] = "true"
    flash.success = r("comments.feedback.posted").t

    component(
      ::Comments::Created,
      formatter: formatter,
      pagination: pagination,
      comment_id: comment.id,
      topic: topic,
      flash: flash
    )
  end
end
