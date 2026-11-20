require "../spec_helper"

describe "Topic title length" do
  it "accepts 120-character titles when creating and editing topics" do
    author = UserFactory.create
    node = SaveNode.create!(name: "标题长度", slug: "title-length", summary: "测试", color: "#16a34a", position: 0)
    title = "题" * Topic::MAX_TITLE_LENGTH
    edited_title = "改" * Topic::MAX_TITLE_LENGTH
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: title, content: "正文")

    topic.title.should eq(title)
    UpdateTopic.update!(topic, title: edited_title).title.should eq(edited_title)
  end

  it "rejects 121-character titles without creating or changing a topic" do
    author = UserFactory.create
    node = SaveNode.create!(name: "标题长度", slug: "title-length", summary: "测试", color: "#16a34a", position: 0)
    title = "题" * (Topic::MAX_TITLE_LENGTH + 1)

    CreateTopic.create(user_id: author.id, node_id: node.id, title: title, content: "正文") do |operation, topic|
      topic.should be_nil
      operation.saved?.should be_false
      operation.errors[:title].should_not be_empty
    end

    TopicQuery.new.any?.should be_false

    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "原来的标题", content: "正文")

    UpdateTopic.update(topic, title: title) do |operation, updated_topic|
      updated_topic.title.should eq("原来的标题")
      operation.saved?.should be_false
      operation.errors[:title].should_not be_empty
    end

    TopicQuery.find(topic.id).title.should eq("原来的标题")
  end

  it "limits both new and edit title inputs to 120 characters" do
    author = UserFactory.create
    node = SaveNode.create!(name: "标题长度", slug: "title-length", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "原标题", content: "正文")

    {"/forum/new", "/forum/#{topic.id}/edit"}.each do |path|
      response = ApiClient.new.get("#{path}?backdoor_user_id=#{author.id}")
      field = XML.parse_html(response.body).xpath_node("//input[@name='topic:title']").not_nil!

      response.status_code.should eq(200)
      field["maxlength"].should eq("120")
    end
  end
end
