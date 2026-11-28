class CommentSectionQuery < CommentSection::BaseQuery
  # 判断评论区是否属于已关闭的主题；文档评论区返回 false。
  def belongs_to_closed_topic? : Bool
    join_topic(TopicQuery.new.closed_at.is_not_nil).any?
  end
end
