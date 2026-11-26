# 按完整主题编号返回编辑器的引用候选，不创建引用关系或发送通知。
class Htmx::Topics::Autocomplete < BrowserAction
  param q : String = ""

  get "/htmx/topics/autocomplete" do
    number = q.strip

    # 检查至少四位数字，但是可能是很大的数字，因此还需要后边判断。
    return json([] of String) unless number.matches?(/\A[1-9][0-9]{3,}\z/)

    topic_id = number.to_i64?

    return json([] of String) unless topic_id

    topics = TopicQuery.new.id(topic_id).results.map do |topic|
      {id: topic.id.to_s, title: topic.title}
    end

    json topics
  end
end
