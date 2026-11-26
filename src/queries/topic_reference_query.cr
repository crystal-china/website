class TopicReferenceQuery < TopicReference::BaseQuery
  # 查询来源仍可见的引用：主题正文检查主题，评论正文复用评论可见性规则并排除撤回。
  def publicly_visible : self
    visible_comment_query = CommentQuery.new
      .publicly_visible_comments
      .withdrawn(false)
      .where("comments.id = topic_references.source_comment_id")
      .query

    visible_comment_query.select("1")
    source_comments_query = Comment::BaseQuery.new.where(
      "EXISTS (#{visible_comment_query.to_prepared_sql})"
    )

    left_join_source_topic(on: TopicQuery.new)
      .left_join_source_comment(on: source_comments_query)
      .where("(topics.id IS NOT NULL OR comments.id IS NOT NULL)")
  end

  # 查出 source 的所有引用关系的 query
  def from_source(source : Topic | Comment) : self
    if source.is_a?(Topic)
      source_topic_id(source.id)
    else
      source_comment_id(source.id)
    end
  end
end
