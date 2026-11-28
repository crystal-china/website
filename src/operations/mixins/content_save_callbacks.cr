# 这个模块负责的功能
# • 保存前生成 HTML，收集提及名单和引用 ID。
# • 保存后同步引用关系。
# • 根据创建／编辑场景发送通知。
# • 确保正文与 HTML 一起写入。
module ContentSaveCallbacks
  # 本次渲染实际生成链接的用户名；仅供保存后的通知使用，不写入数据库。
  getter mentioned_login_names = [] of String
  getter referenced_topic_ids = Set(Int64).new
  getter newly_referenced_topics = [] of Topic

  macro included
    before_save prepare_rendered_content
    after_save sync_topic_references
  end

  private def sync_topic_references(record : Topic | Comment) : Nil
    return unless content.changed?

    ids = referenced_topic_ids

    # 这里加 new_record?，是为了排除，编辑时，有可能删除 #123,  来移除之前的引用。
    return if new_record? && ids.empty?

    if record.is_a?(Comment)
      record = CommentQuery.preload_comment_section(record)
    end

    @newly_referenced_topics = TopicReferences.sync(
      record,
      ids
    )
  end

  private def prepare_rendered_content : Nil
    # avram 默认把空字符串，纯白字符当作 nil，让这个字段可以接受 "" 空字符串
    content_html.allow_blank = true

    return unless content.changed? && (source = content.value)

    rendered = UserMarkdown.render(source)
    content_html.value = rendered[:html]
    @mentioned_login_names = rendered[:mentions]
    @referenced_topic_ids = rendered[:referenced_topic_ids]
  end

  # 发送主题创建通知，或编辑时的提及、引用、管理员编辑及节点移动通知。
  private def send_content_notifications(
    *,
    topic : Topic,
    actor_id : Int64 = topic.user_id,
  ) : Nil
    if new_record?
      NotificationDelivery.topic_created(
        topic,
        mentioned_login_names,
        newly_referenced_topics
      )
    else
      NotificationDelivery.content_updated(
        topic,
        actor_id,
        mentioned_login_names,
        newly_referenced_topics
      ) if content.changed?

      NotificationDelivery.edited_by_admin(topic, actor_id) if title.changed? || content.changed?
      NotificationDelivery.topic_moved_by_admin(topic, actor_id) if node_id.changed?
    end
  end

  # 发送评论创建通知，或编辑时的提及、引用及管理员编辑通知。
  private def send_content_notifications(
    *,
    comment : Comment,
    actor_id : Int64 = comment.user_id,
  ) : Nil
    return unless content.changed?

    if new_record?
      NotificationDelivery.comment_created(
        comment,
        mentioned_login_names,
        newly_referenced_topics
      )
    else
      NotificationDelivery.content_updated(
        comment,
        actor_id,
        mentioned_login_names,
        newly_referenced_topics
      )
      NotificationDelivery.edited_by_admin(comment, actor_id)
    end
  end

  def changes : Hash(Symbol, String?)
    fields = super
    # 正文 UPDATE 也必须携带本次生成的 HTML，避免旧对象保存时留下不配套的内容。
    fields[:content_html] = content_html.value if fields.has_key?(:content)

    fields
  end
end
