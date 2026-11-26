require "../../../spec_helper"

private def topic_autocomplete_target : Topic
  author = UserFactory.create
  node = SaveNode.create!(name: "引用补全", slug: "reference-autocomplete", summary: "测试", color: "#0284c7", position: 0)

  CreateTopic.create!(id: 1234_i64, user_id: author.id, node_id: node.id, title: "Crystal Web 应用", content: "正文")
end

describe Htmx::Topics::Autocomplete do
  it "connects the shared Markdown editor to the topic lookup endpoint" do
    user = UserFactory.create
    response = ApiClient.new.get("/forum/new?backdoor_user_id=#{user.id}")
    document = XML.parse_html(response.body)
    textarea = document.xpath_node("//textarea[@data-topics-autocomplete-url]").not_nil!

    response.status_code.should eq(200)
    textarea["data-topics-autocomplete-url"].should eq(Htmx::Topics::Autocomplete.path)
    textarea["data-users-autocomplete-url"].should eq(Htmx::Users::Autocomplete.path)
  end

  it "requires login and returns only the exact topic number and title without creating references or notifications" do
    topic = topic_autocomplete_target
    client = ApiClient.new

    client.headers("HX-Request-Type": "partial").get("/htmx/topics/autocomplete?q=1234").status_code.should eq(401)
    response = client.get("/htmx/topics/autocomplete?q=1234&backdoor_user_id=#{topic.user_id}")
    candidates = JSON.parse(response.body).as_a

    response.status_code.should eq(200)
    candidates.size.should eq(1)
    candidates.first.as_h.keys.sort.should eq(["id", "title"])
    candidates.first["id"].as_s.should eq("1234")
    candidates.first["title"].as_s.should eq(topic.title)
    TopicReferenceQuery.new.any?.should be_false
    NotificationQuery.new.any?.should be_false
  end

  it "requires at least four digits, rejects malformed or overflowing IDs, and does not search by prefix or title" do
    topic = topic_autocomplete_target

    ["", "1", "12", "123", "01234", "-1234", "1234abc", "1234.0", "1234%", "1234_", "9223372036854775808", "9999", "12345", topic.title].each do |number|
      params = URI::Params.encode({"q" => number, "backdoor_user_id" => topic.user_id.to_s})
      response = ApiClient.new.get("/htmx/topics/autocomplete?#{params}")

      response.status_code.should eq(200)
      JSON.parse(response.body).as_a.should be_empty
    end
  end

  it "allows closed topics but excludes soft-deleted topics" do
    topic = topic_autocomplete_target
    author = UserQuery.find(topic.user_id)

    SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed)
    response = ApiClient.new.get("/htmx/topics/autocomplete?q=1234&backdoor_user_id=#{author.id}")

    JSON.parse(response.body).as_a.size.should eq(1)
    DeleteTopic.delete!(topic.reload)
    response = ApiClient.new.get("/htmx/topics/autocomplete?q=1234&backdoor_user_id=#{author.id}")

    JSON.parse(response.body).as_a.should be_empty
  end
end
