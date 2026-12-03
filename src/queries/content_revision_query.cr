class ContentRevisionQuery < ContentRevision::BaseQuery
  # 查询一篇主题或一条评论的历史版本。
  def for_source(source : Topic | Comment) : self
    if source.is_a?(Topic)
      topic_id(source.id)
    else
      comment_id(source.id)
    end
  end
end
