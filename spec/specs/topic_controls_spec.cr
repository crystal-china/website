require "../spec_helper"

describe "Topic controls after commenting" do
  it "returns to the forum through partial navigation and preserves the deletion success message" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Delete feedback", slug: "delete-feedback", summary: "Topics", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Delete feedback", content: "Body")

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = ApiClient.new.headers("HX-Request": "true").delete("/forum/#{topic.id}?backdoor_user_id=#{author.id}")

      response.status_code.should eq(200)
      response.headers["HX-Redirect"]?.should be_nil
      location = JSON.parse(response.headers["HX-Location"])
      location["path"].as_s.should eq(Forum::Index.path)
      location["target"].as_s.should eq("#forum-content")
      location["swap"].as_s.should eq("outerHTML show:top showTarget:body")
      TopicQuery.new.only_soft_deleted.id(topic.id).any?.should be_true

      headers = HTTP::Headers.new
      HTTP::Cookies.from_server_headers(response.headers).add_request_headers(headers)
      response = ApiClient.new.headers(Cookie: headers["Cookie"], "HX-Request-Type": "partial").get(location["path"].as_s)
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      response.body.should_not contain("<!DOCTYPE")
      document.xpath_node("//section[@id='forum-content']//section[@id='forum-topics']").should_not be_nil
      document.xpath_node("//article/header/h1").should be_nil
      document.xpath_node("//head/link[@rel='canonical']").not_nil!["href"].should eq(Forum::Index.url)
      flash = document.xpath_node("//hx-partial[@hx-target='#page-flash']//div[contains(@class, 'flash-message--success')]").not_nil!
      flash.content.should contain(Rosetta.find("forum.delete.topic_deleted").t)
    end
  end

  it "removes the author's delete button without replacing the topic or redirecting" do
    author = UserFactory.create
    node = SaveNode.create!(name: "主题操作", slug: "topic-controls", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "主题操作", content: "主题正文")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    client = ApiClient.new
    response = client.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}")
    controls_path = "//div[@id='topic-#{topic.id}-controls']"
    delete_path = "//button[@hx-delete='/forum/#{topic.id}']"

    response.status_code.should eq(200)
    XML.parse_html(response.body).xpath_node("#{controls_path}#{delete_path}").should_not be_nil

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = client.post(
        "/htmx/comments?backdoor_user_id=#{author.id}",
        comment_section_id: thread.id,
        content: "第一条评论"
      )
      document = XML.parse_html(response.body)
      partial_path = "//hx-partial[@hx-target='#topic-#{topic.id}-controls'][@hx-swap='outerHTML']"

      response.status_code.should eq(200)
      response.headers["Location"]?.should be_nil
      document.xpath_node("//div[@id='comments']").should_not be_nil
      document.xpath_node("#{partial_path}#{controls_path}").should_not be_nil
      document.xpath_node("#{partial_path}//a[@href='/forum/#{topic.id}/edit']").should_not be_nil
      document.xpath_node(delete_path).should be_nil
      document.xpath_node("//h1").should be_nil
      client.delete("/forum/#{topic.id}?backdoor_user_id=#{author.id}").status_code.should eq(409)
    end
  end

  it "allows topic deletion after all replies are soft deleted and refreshes the author's controls" do
    author = UserFactory.create
    other = UserFactory.create
    node = SaveNode.create!(name: "删除回复", slug: "deleted-topic-replies", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "回复全部删除后可删", content: "正文")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "根评论")
    child = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "子评论")
    last = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "最后一条")
    client = ApiClient.new
    partial_path = "//hx-partial[@hx-target='#topic-#{topic.id}-controls']"
    delete_path = "//button[@hx-delete='/forum/#{topic.id}']"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      client.post("/htmx/comments/#{child.id}/withdraw?backdoor_user_id=#{author.id}").status_code.should eq(200)
      client.delete("/forum/#{topic.id}?backdoor_user_id=#{author.id}").status_code.should eq(409)
      client.delete("/htmx/comments/#{child.id}?backdoor_user_id=#{author.id}").status_code.should eq(200)

      response = client.delete("/htmx/comments/#{root.id}?backdoor_user_id=#{author.id}")
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node(partial_path).should_not be_nil
      document.xpath_node("#{partial_path}#{delete_path}").should be_nil
      client.delete("/forum/#{topic.id}?backdoor_user_id=#{author.id}").status_code.should eq(409)

      response = client.delete("/htmx/comments/#{last.id}?backdoor_user_id=#{author.id}")

      response.status_code.should eq(200)
      XML.parse_html(response.body).xpath_node("#{partial_path}#{delete_path}").should_not be_nil
      CommentQuery.new.comment_section_id(thread.id).only_soft_deleted.select_count.should eq(3)

      response = client.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}")

      response.status_code.should eq(200)
      XML.parse_html(response.body).xpath_node(delete_path).should_not be_nil
      client.delete("/forum/#{topic.id}?backdoor_user_id=#{other.id}").status_code.should eq(403)

      CommentQuery.new.only_soft_deleted.id(root.id).first.restore

      response = client.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}")

      XML.parse_html(response.body).xpath_node(delete_path).should be_nil
      client.delete("/forum/#{topic.id}?backdoor_user_id=#{author.id}").status_code.should eq(409)
      client.delete("/htmx/comments/#{root.id}?backdoor_user_id=#{author.id}").status_code.should eq(200)
      client.delete("/forum/#{topic.id}?backdoor_user_id=#{author.id}").status_code.should eq(303)
      TopicQuery.new.only_soft_deleted.id(topic.id).any?.should be_true
    end
  end

  it "keeps administrators' delete permission and does not update topic controls for document comments" do
    admin_email = User.super_admin_email
    User.super_admin_email = "topic-controls-admin@example.com"
    admin = UserFactory.create &.email("topic-controls-admin@example.com")
    node = SaveNode.create!(name: "管理员主题操作", slug: "admin-topic-controls", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "管理员主题", content: "正文")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    doc = SaveDoc.create!(path_index: "/docs/topic-controls", content: "文档正文")
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    client = ApiClient.new

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = client.post(
        "/htmx/comments?backdoor_user_id=#{admin.id}",
        comment_section_id: thread.id,
        content: "管理员评论"
      )
      partial_path = "//hx-partial[@hx-target='#topic-#{topic.id}-controls']"

      response.status_code.should eq(200)
      XML.parse_html(response.body).xpath_node("#{partial_path}//button[@hx-delete='/forum/#{topic.id}']").should_not be_nil

      response = client.post(
        "/htmx/comments?backdoor_user_id=#{admin.id}",
        comment_section_id: doc_thread.id,
        content: "文档评论"
      )
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node("//div[@id='comments']").should_not be_nil
      document.xpath_node("//hx-partial[starts-with(@hx-target, '#topic-')]").should be_nil
    end
  ensure
    if admin_email
      User.super_admin_email = admin_email
    end
  end
end
