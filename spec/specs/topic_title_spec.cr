require "../spec_helper"

describe "Topic title length" do
  it "accepts titles at the length limit when creating and editing topics" do
    author = UserFactory.create
    node = SaveNode.create!(name: "标题长度", slug: "title-length", summary: "测试", color: "#16a34a", position: 0)
    title = "题" * Topic::MAX_TITLE_LENGTH
    edited_title = "改" * Topic::MAX_TITLE_LENGTH
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: title, content: "正文")

    topic.title.should eq(title)
    UpdateTopic.update!(topic, title: edited_title, actor_id: topic.user_id).title.should eq(edited_title)
  end

  it "rejects titles above the length limit without creating or changing a topic" do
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

    UpdateTopic.update(topic, title: title, actor_id: topic.user_id) do |operation, updated_topic|
      updated_topic.title.should eq("原来的标题")
      operation.saved?.should be_false
      operation.errors[:title].should_not be_empty
    end

    TopicQuery.find(topic.id).title.should eq("原来的标题")
  end

  it "includes the current character count in translated errors for creating and editing" do
    author = UserFactory.create
    node = SaveNode.create!(name: "标题长度", slug: "title-length", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "原标题", content: "正文")
    title = "题" * (Topic::MAX_TITLE_LENGTH + 1)
    expected_errors = {
      "zh-CN" => "长度不能超过 #{Topic::MAX_TITLE_LENGTH} 个字符（当前 #{title.size} 个字符）",
      "en"    => "must not exceed #{Topic::MAX_TITLE_LENGTH} characters (currently #{title.size})",
    }

    expected_errors.each do |locale, message|
      Rosetta.with_locale(locale) do
        CreateTopic.create(user_id: author.id, node_id: node.id, title: title, content: "正文") do |operation, record|
          operation.saved?.should be_false
          operation.title.errors.should eq([message])
          record.should be_nil
        end

        UpdateTopic.update(topic, title: title, actor_id: topic.user_id) do |operation, record|
          operation.saved?.should be_false
          operation.title.errors.should eq([message])
          record.title.should eq(topic.title)
        end
      end
    end
  end

  it "uses the same length limit on both new and edit title inputs" do
    author = UserFactory.create
    node = SaveNode.create!(name: "标题长度", slug: "title-length", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "原标题", content: "正文")

    {"/forum/new", "/forum/#{topic.id}/edit"}.each do |path|
      response = ApiClient.new.get("#{path}?backdoor_user_id=#{author.id}")
      field = XML.parse_html(response.body).xpath_node("//input[@name='topic:title']").not_nil!

      response.status_code.should eq(200)
      field["maxlength"].should eq(Topic::MAX_TITLE_LENGTH.to_s)
    end
  end
end
