# 置顶区和最新发布卡片只读取创建主题链接所需的字段。
class TopicLink < BaseModel
  view :topics do
    column id : Int64
    column title : String
  end
end
