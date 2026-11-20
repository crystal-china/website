require "../spec_helper"

describe "Forum topic header" do
  it "shows a back button with a filtered topic list fallback on full and partial pages" do
    author = UserFactory.create
    reader = UserFactory.create
    node = SaveNode.create!(name: "返回列表", slug: "back-to-list", summary: "返回测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "返回入口", content: "正文")
    fallback_path = Forum::Index.with(node: node.slug, following: true, only_show_unread: true).path
    path = "/forum/#{topic.id}?node=#{node.slug}&following=true&only_show_unread=true&backdoor_user_id=#{reader.id}"

    {"zh-CN" => "返回", "en" => "Back"}.each do |locale, label|
      {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
        response = client.get("#{path}&locale=#{locale}")
        document = XML.parse_html(response.body)
        button = document.xpath_node("//article/header/div/button[contains(@script, 'go back')]").not_nil!

        response.status_code.should eq(200)
        button.content.should eq(label)
        button["type"].should eq("button")
        button["script"].should contain("if window.history.length > 1")
        button["script"].should contain("go to url #{fallback_path.to_json}")
        button.xpath_node("./img").not_nil!["alt"].should eq("")
      end
    end

    response = ApiClient.new.get("/forum/#{topic.id}")
    button = XML.parse_html(response.body).xpath_node("//article/header/div/button[contains(@script, 'go back')]").not_nil!

    button["script"].should contain("go to url #{Forum::Index.path.to_json}")
  end

  it "shows a compact last reply alongside the metadata in full and partial topic pages" do
    author = UserFactory.create
    replier = UserFactory.create
    node = SaveNode.create!(name: "最后回复", slug: "last-reply-header", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "详情页最后回复", content: "正文")
    thread = CommentThreadQuery.new.topic_id(topic.id).first
    last_reply_path = "//article/header/div/p/span[time][2]"
    response = ApiClient.new.get("/forum/#{topic.id}")

    XML.parse_html(response.body).xpath_node(last_reply_path).should be_nil

    reply = CreateComment.create!(user_id: replier.id, comment_thread_id: thread.id, content: "新的回复")

    {"zh-CN" => {"最后由", "发布于"}, "en" => {"Last reply by", "Posted"}}.each do |locale, labels|
      {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
        response = client.get("/forum/#{topic.id}?locale=#{locale}")
        document = XML.parse_html(response.body)
        last_reply = document.xpath_node(last_reply_path).not_nil!

        response.status_code.should eq(200)
        last_reply.content.should contain(labels[0])
        last_reply.content.should contain(replier.nickname)
        last_reply.content.should_not contain("@#{replier.login_name}")
        last_reply.content.strip.starts_with?("·").should be_false
        last_reply.xpath_node("parent::p/span[1]/time").should_not be_nil
        last_reply.xpath_node("./a").not_nil!["href"].should eq(Users::Show.with(login_name: replier.login_name).path)
        last_reply.xpath_node("./time").not_nil!["datetime"].should eq(reply.created_at.to_rfc3339)
        document.xpath_node("//header/div/p").not_nil!.content.should contain(labels[1])
      end
    end
  end

  it "places icon-only editing controls beside metadata, below the full-width title" do
    author = UserFactory.create
    node = SaveNode.create!(name: "测试", slug: "topic-header", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Channel 关闭后如何让生产者正常退出（补充复现步骤）", content: "正文")

    {"zh-CN" => {"编辑", "删除"}, "en" => {"Edit", "Delete"}}.each do |locale, labels|
      response = ApiClient.new.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}&locale=#{locale}")
      document = XML.parse_html(response.body)
      header = document.xpath_node("//article/header[h1]").not_nil!
      edit = header.xpath_node(".//div[@id='topic-#{topic.id}-controls']/a[@href='/forum/#{topic.id}/edit']").not_nil!
      delete = header.xpath_node(".//div[@id='topic-#{topic.id}-controls']/button[@hx-delete='/forum/#{topic.id}']").not_nil!

      response.status_code.should eq(200)
      header.xpath_node("./h1").not_nil!.content.should eq(topic.title)
      header.xpath_node("./div/p/span[1]/time").should_not be_nil
      edit["title"].should eq(labels[0])
      delete["title"].should eq(labels[1])

      {edit, delete}.each do |control|
        control.content.strip.should be_empty
        control.xpath_node("./img").not_nil!["alt"].should eq(control["title"])
      end

      delete["hx-confirm"].should_not be_empty
      delete["hx-disable"].should eq("this")
    end
  end

  it "shows an icon-only follow button for readers and hides editing controls from readers and guests" do
    author = UserFactory.create
    reader = UserFactory.create
    node = SaveNode.create!(name: "测试", slug: "reader-header", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "主题", content: "正文")

    {"", "?backdoor_user_id=#{reader.id}"}.each do |params|
      response = ApiClient.new.get("/forum/#{topic.id}#{params}")
      header = XML.parse_html(response.body).xpath_node("//article/header[h1]").not_nil!

      response.status_code.should eq(200)
      header.xpath_node(".//a[@href='/forum/#{topic.id}/edit']").should be_nil
      header.xpath_node(".//button[@hx-delete='/forum/#{topic.id}']").should be_nil
    end

    response = ApiClient.new.get("/forum/#{topic.id}?backdoor_user_id=#{reader.id}")
    follow = XML.parse_html(response.body).xpath_node("//button[@hx-post='/forum/#{topic.id}/follow']").not_nil!

    follow.content.strip.should be_empty
    follow.xpath_node("./img").not_nil!["alt"].should eq("关注")
    follow["class"].should contain("icon-action-button")
  end
end
