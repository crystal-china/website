require "../spec_helper"

describe "Forum topic header" do
  it "scrolls to the top through hyperscript without navigating or resetting comment focus" do
    author = UserFactory.create
    reader = UserFactory.create
    node = SaveNode.create!(name: "标题导航", slug: "topic-title-link", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "点击标题回到开头", content: "正文")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "定位评论")
    topic_path = Forum::Show.with(id: topic.id, node: node.slug, following: true, only_show_unread: true).path

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      response = client.get("#{topic_path}&page=2&comment_id=#{comment.id}&backdoor_user_id=#{reader.id}")
      document = XML.parse_html(response.body)
      title_link = document.xpath_node("//article/header/h1/a").not_nil!

      response.status_code.should eq(200)
      title_link.content.should eq(topic.title)
      title_link["href"].should eq("#")
      title_link["class"].split.should contain("block")
      title_link["hx-boost"].should eq("false")
      title_link["hx-target"]?.should be_nil
      title_link["hx-swap"]?.should be_nil
      title_link["hx-sync"]?.should be_nil
      title_link["script"].should contain("halt the event")
      title_link["script"].should contain("scroll to the top of <body/> smoothly")

      comments_path = document.xpath_node("//div[@id='comments']").not_nil!["hx-get"]
      query = URI.parse(comments_path).query_params

      query["comment_section_id"].should eq(thread.id.to_s)
      query["comment_id"].should eq(comment.id.to_s)
    end
  end

  it "keeps the desktop title and metadata together below the site navbar on full and partial pages" do
    author = UserFactory.create
    node = SaveNode.create!(name: "置顶标题", slug: "sticky-topic-header", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "滚动时保留标题和用户信息", content: "正文仍然正常滚动")

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      response = client.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}")
      document = XML.parse_html(response.body)
      header = document.xpath_node("//article/header[h1]").not_nil!

      response.status_code.should eq(200)
      header["class"].split.should contain("lg:sticky")
      header["class"].split.should contain("lg:top-[var(--navbar-height)]")
      header["class"].split.should contain("lg:-mt-[var(--page-gap)]")
      header["class"].split.should contain("lg:pt-[var(--page-gap)]")
      header["class"].split.should contain("lg:z-30")
      header["class"].split.should contain("bg-[#F4F6F8]")
      header.xpath_node("./h1").not_nil!.content.should eq(topic.title)
      header.xpath_node("./div/p").not_nil!.content.should contain(author.nickname)
      header.xpath_node(".//div[@id='topic-#{topic.id}-controls']").should_not be_nil
      header.xpath_node("following-sibling::div[1]").not_nil!.content.should contain(topic.content)
    end
  end

  it "places an icon-only back button before the category on full and partial pages" do
    author = UserFactory.create
    reader = UserFactory.create
    node = SaveNode.create!(name: "返回列表", slug: "back-to-list", summary: "返回测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "返回入口", content: "正文")
    fallback_path = Forum::Index.with(node: node.slug, following: true, only_show_unread: true, order_by: "desc").path
    path = "/forum/#{topic.id}?node=#{node.slug}&following=true&only_show_unread=true&backdoor_user_id=#{reader.id}"

    {"zh-CN" => "返回", "en" => "Back"}.each do |locale, label|
      {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
        response = client.get("#{path}&locale=#{locale}")
        document = XML.parse_html(response.body)
        button = document.xpath_node("//article/header/div/p/button[contains(@script, 'go back')]").not_nil!
        heading = document.xpath_node("//article/header/h1").not_nil!

        response.status_code.should eq(200)
        button.content.strip.should be_empty
        button["title"].should eq(label)
        button["type"].should eq("button")
        button["script"].should contain("if window.history.length > 1")
        button["script"].should contain("go to url #{fallback_path.to_json}")
        button.xpath_node("./img").not_nil!["src"].should eq(Lucky::AssetHelpers.asset("svgs/actions/back.svg"))
        button.xpath_node("./img").not_nil!["alt"].should eq(label)
        button.xpath_node("./img").not_nil!["class"].should eq("h-5.5 w-5.5 opacity-60")
        button["class"].should eq("inline-flex h-8 w-8 shrink-0 cursor-pointer items-center justify-start rounded-md border-0 bg-transparent p-0 text-gray-500 hover:bg-gray-100 hover:text-gray-900")
        button.xpath_node("following-sibling::*[1]").not_nil!.content.should eq(node.name)
        button["class"].should_not contain("min-[100rem]:hidden")
        document.xpath_nodes("//button[contains(@script, 'go back')]").size.should eq(1)
        document.xpath_node("//aside//button[contains(@script, 'go back')]").should be_nil
        heading["class"].should_not contain("pl-11")
        heading["class"].should_not contain("text-balance")
        document.xpath_node("//article/header/button").should be_nil
        document.xpath_node("//article/header/div/p/a").not_nil!.content.should eq(node.name)
        document.xpath_nodes("//article/header/div").size.should eq(1)
      end
    end

    response = ApiClient.new.get("/forum/#{topic.id}")
    button = XML.parse_html(response.body).xpath_node("//article/header/div/p/button[contains(@script, 'go back')]").not_nil!

    button["script"].should contain("go to url #{Forum::Index.path.to_json}")
  end

  it "preserves a maximum-length title without balanced wrapping" do
    author = UserFactory.create
    node = SaveNode.create!(name: "长标题", slug: "long-title-header", summary: "测试", color: "#16a34a", position: 0)
    title = "题" * Topic::MAX_TITLE_LENGTH
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: title, content: "正文")

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      response = client.get("/forum/#{topic.id}")
      heading = XML.parse_html(response.body).xpath_node("//article/header/h1").not_nil!

      response.status_code.should eq(200)
      heading.content.should eq(title)
      heading["class"].should_not contain("pl-11")
      heading["class"].should_not contain("text-balance")
      heading["class"].should contain("break-words")
    end
  end

  it "shows a compact last reply alongside the metadata in full and partial topic pages" do
    author = UserFactory.create
    replier = UserFactory.create
    node = SaveNode.create!(name: "最后回复", slug: "last-reply-header", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "详情页最后回复", content: "正文")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    last_reply_path = "//article/header/div/p/span[time][2]"
    response = ApiClient.new.get("/forum/#{topic.id}")

    XML.parse_html(response.body).xpath_node(last_reply_path).should be_nil

    reply = CreateComment.create!(user_id: replier.id, comment_section_id: thread.id, content: "新的回复")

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
      operation_group = header.xpath_node(".//div[@id='topic-#{topic.id}-controls']/parent::div").not_nil!

      response.status_code.should eq(200)
      header.xpath_node("./h1").not_nil!.content.should eq(topic.title)
      header.xpath_node("./div/p/span[1]/time").should_not be_nil
      edit["title"].should eq(labels[0])
      delete["title"].should eq(labels[1])
      operation_group["class"].should eq("ml-auto flex shrink-0 items-center gap-0")
      delete["class"].should eq("icon-action-button icon-action-danger")
      delete.xpath_node("parent::div").not_nil!["class"].should eq("flex items-center gap-0")
      delete.xpath_node("./img").not_nil!["class"].should eq("h-4 w-4 brightness-80")
      operation_group.xpath_node("./button[contains(@script, 'go back')]").should be_nil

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
