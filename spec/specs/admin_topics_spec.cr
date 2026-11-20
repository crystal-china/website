require "../spec_helper"

describe "Admin topics" do
  around_each do |example|
    previous_emails = ENV["ADMIN_EMAILS"]?
    ENV["ADMIN_EMAILS"] = "topics-admin@example.com"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      example.run
    end
  ensure
    if previous_emails
      ENV["ADMIN_EMAILS"] = previous_emails
    else
      ENV.delete("ADMIN_EMAILS")
    end
  end

  it "requires sign-in and prevents ordinary authors from managing topics through the admin routes" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Protected", slug: "protected", summary: "Topics", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Protected topic", content: "Body")
    response = ApiClient.new.get("/admin/topics")

    response.status_code.should eq(303)
    response.headers["Location"].should eq(SignIns::New.path)
    ApiClient.new.headers("HX-Request-Type": "partial").get("/admin/topics").status_code.should eq(401)
    ApiClient.new.get("/admin/topics?backdoor_user_id=#{author.id}").status_code.should eq(404)
    ApiClient.new.delete("/admin/topics/#{topic.id}?backdoor_user_id=#{author.id}").status_code.should eq(404)
    TopicQuery.new.id(topic.id).any?.should be_true
  end

  it "shows translated topic information and links to existing detail and edit pages" do
    admin = UserFactory.create &.email("topics-admin@example.com")
    author = UserFactory.create
    node = SaveNode.create!(name: "Metadata", slug: "metadata", summary: "Topics", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Managed topic", content: "Body")
    thread = CommentThreadQuery.new.topic_id(topic.id).first

    CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "Reply")
    AppDatabase.exec("UPDATE topics SET view_count = 12 WHERE id = $1", topic.id)

    {
      "zh-CN" => {"标题", "作者", "节点", "发布时间", "回复数", "浏览量", "操作", "标题或正文", "全部节点", "编辑", "删除"},
      "en"    => {"Title", "Author", "Node", "Published", "Replies", "View count", "Actions", "Title or content", "All nodes", "Edit", "Delete"},
    }.each do |locale, labels|
      response = ApiClient.new.get("/admin/topics?node_id=&backdoor_user_id=#{admin.id}&locale=#{locale}")
      document = XML.parse_html(response.body)
      form = document.xpath_node("//main//form").not_nil!
      row = document.xpath_node("//tbody/tr[td/a[@href='/forum/#{topic.id}']]").not_nil!
      author_input = form.xpath_node(".//input[@name='login_name']").not_nil!
      delete = row.xpath_node(".//button[@hx-delete]").not_nil!
      sidebar_link = document.xpath_node("//main//aside//a[@href='/admin/topics']").not_nil!

      response.status_code.should eq(200)
      response.body.should contain("<!DOCTYPE")
      document.xpath_nodes("//thead/tr/th").map(&.content).should eq(labels[0..6].to_a)
      form["action"].should eq("/admin/topics")
      form["method"].should eq("get")
      form.xpath_node(".//input[@name='q']").not_nil!["placeholder"].should eq(labels[7])
      form.xpath_node(".//select[@name='node_id']/option[@value='']").not_nil!.content.should eq(labels[8])
      author_input["data-users-autocomplete-url"].should eq(Htmx::Users::Autocomplete.path)
      author_input.parent.not_nil!.xpath_node("./div[contains(@class, 'user-autocomplete-options')]").should_not be_nil
      sidebar_link["class"].should contain("bg-gray-900")
      row.xpath_node("./td[1]/a").not_nil!.content.should eq(topic.title)
      row.xpath_node("./td[2]//a[@href='#{Users::Show.with(login_name: author.login_name).path}']").should_not be_nil
      row.xpath_node("./td[3]").not_nil!.content.should eq(node.name)
      row.xpath_node("./td[4]/time").not_nil!["datetime"].should eq(topic.created_at.to_rfc3339)
      row.xpath_node("./td[5]").not_nil!.content.should eq("1")
      row.xpath_node("./td[6]").not_nil!.content.should eq("12")
      row.xpath_nodes("./td").size.should eq(7)
      row["class"].should contain("has-[[data-topic-status=closed]]:bg-gray-100")
      row.xpath_node(".//*[@id='topic-#{topic.id}-status-button']").not_nil!["data-topic-status"].should eq("open")
      row.xpath_node(".//*[@id='topic-#{topic.id}-status']").should be_nil
      edit = row.xpath_node(".//a[@href='/forum/#{topic.id}/edit']").not_nil!

      edit.content.strip.should be_empty
      edit["title"].should eq(labels[9])
      edit.xpath_node("./img").not_nil!["alt"].should eq(labels[9])
      URI.parse(delete["hx-delete"]).path.should eq("/admin/topics/#{topic.id}")
      delete.content.strip.should be_empty
      delete["title"].should eq(labels[10])
      delete.xpath_node("./img").not_nil!["alt"].should eq(labels[10])
      delete["hx-confirm"].should_not be_empty
      delete["hx-disable"].should eq("this")
      TopicQuery.find(topic.id).view_count.should eq(12)
    end
  end

  it "combines keyword, exact author login name and node filters while excluding deleted topics" do
    admin = UserFactory.create &.email("topics-admin@example.com")
    author = UserFactory.create &.login_name("TopicAuthor")
    other_author = UserFactory.create
    node = SaveNode.create!(name: "Selected", slug: "selected", summary: "Topics", color: "#16a34a", position: 0)
    other_node = SaveNode.create!(name: "Other", slug: "other", summary: "Topics", color: "#0284c7", position: 1)
    target = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Searchable title", content: "Body")
    body_match = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Other title", content: "Searchable body")
    wrong_keyword = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Unrelated", content: "Body")
    wrong_author = CreateTopic.create!(user_id: other_author.id, node_id: node.id, title: "Searchable author", content: "Body")
    wrong_node = CreateTopic.create!(user_id: author.id, node_id: other_node.id, title: "Searchable node", content: "Body")
    deleted = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Searchable deleted", content: "Body")

    DeleteTopic.delete!(deleted)

    response = ApiClient.new.get("/admin/topics?q=%20SEARCHABLE%20&login_name=%20topicauthor%20&node_id=#{node.id}&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)
    paths = document.xpath_nodes("//tbody/tr/td[1]/a").map(&.["href"])

    response.status_code.should eq(200)
    paths.should eq([body_match, target].map { |topic| Forum::Show.with(id: topic.id).path })
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("SEARCHABLE")
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq("topicauthor")
    document.xpath_node("//select[@name='node_id']/option[@selected]").not_nil!["value"].should eq(node.id.to_s)

    {
      "q=searchable"           => [wrong_node, wrong_author, body_match, target],
      "login_name=TOPICAUTHOR" => [wrong_node, wrong_keyword, body_match, target],
      "node_id=#{node.id}"     => [wrong_author, wrong_keyword, body_match, target],
    }.each do |filters, expected|
      response = ApiClient.new.get("/admin/topics?#{filters}&backdoor_user_id=#{admin.id}")
      paths = XML.parse_html(response.body).xpath_nodes("//tbody/tr/td[1]/a").map(&.["href"])

      response.status_code.should eq(200)
      paths.should eq(expected.map { |topic| Forum::Show.with(id: topic.id).path })
    end
  end

  it "treats LIKE wildcards and backslashes in titles and content as literal text" do
    admin = UserFactory.create &.email("topics-admin@example.com")
    node = SaveNode.create!(name: "Escaping", slug: "escaping", summary: "Topics", color: "#16a34a", position: 0)
    title_match = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "100%_topic", content: "Body")
    body_match = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Body match", content: "back\\slash")

    CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "100XAtopic", content: "backslash")

    {"%" => title_match, "_" => title_match, "\\" => body_match}.each do |keyword, topic|
      response = ApiClient.new.get("/admin/topics?q=#{URI.encode_www_form(keyword)}&backdoor_user_id=#{admin.id}")
      paths = XML.parse_html(response.body).xpath_nodes("//tbody/tr/td[1]/a").map(&.["href"])

      response.status_code.should eq(200)
      paths.should eq([Forum::Show.with(id: topic.id).path])
    end
  end

  it "paginates newest topics first and preserves all filters in pagination links" do
    admin = UserFactory.create &.email("topics-admin@example.com")
    node = SaveNode.create!(name: "Pagination", slug: "pagination", summary: "Topics", color: "#16a34a", position: 0)
    topics = Array.new(App::DEFAULT_PER_PAGE + 1) do |index|
      CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Paged topic #{index}", content: "Body")
    end
    response = ApiClient.new.get("/admin/topics?q=Paged%20topic&login_name=#{admin.login_name}&node_id=#{node.id}&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)
    paths = document.xpath_nodes("//tbody/tr/td[1]/a").map(&.["href"])
    next_path = document.xpath_node("//main//nav/a[contains(@href, 'page=2')]").not_nil!["href"]
    filters = URI.parse(next_path).query_params

    response.status_code.should eq(200)
    paths.should eq(topics.reverse.first(App::DEFAULT_PER_PAGE).map { |topic| Forum::Show.with(id: topic.id).path })
    filters["q"].should eq("Paged topic")
    filters["login_name"].should eq(admin.login_name)
    filters["node_id"].should eq(node.id.to_s)
    document.xpath_node("//form//input[@name='page']").should be_nil

    response = ApiClient.new.get(next_path)
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    response.body.should contain("<!DOCTYPE")
    document.xpath_nodes("//tbody/tr/td[1]/a").map(&.["href"]).should eq([Forum::Show.with(id: topics.first.id).path])
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("Paged topic")
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq(admin.login_name)
    document.xpath_node("//select[@name='node_id']/option[@selected]").not_nil!["value"].should eq(node.id.to_s)
  end

  it "shows an empty state for unmatched keywords, authors and nodes" do
    admin = UserFactory.create &.email("topics-admin@example.com")
    node = SaveNode.create!(name: "Empty", slug: "empty", summary: "Topics", color: "#16a34a", position: 0)

    CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Existing topic", content: "Body")

    {"q=no-matching-topic", "login_name=missing-user", "node_id=#{Int64::MAX}"}.each do |filters|
      response = ApiClient.new.get("/admin/topics?#{filters}&backdoor_user_id=#{admin.id}&locale=en")
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node("//main").not_nil!.content.should contain("No matching topics.")
      document.xpath_node("//table").should be_nil
      document.xpath_node("//main//form").should_not be_nil
    end
  end

  it "soft deletes topics with replies, notifies the author, and returns HTMX to the filtered list" do
    admin = UserFactory.create &.email("topics-admin@example.com")
    author = UserFactory.create
    node = SaveNode.create!(name: "Deletion", slug: "deletion", summary: "Topics", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Delete target", content: "Body")
    thread = CommentThreadQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "Reply")
    response = ApiClient.new.headers("HX-Request-Type": "full").delete(
      "/admin/topics/#{topic.id}?backdoor_user_id=#{admin.id}",
      q: "Delete target",
      login_name: author.login_name,
      node_id: node.id,
      actor_id: author.id
    )
    path = response.headers["HX-Redirect"]
    filters = URI.parse(path).query_params

    response.status_code.should eq(200)
    URI.parse(path).path.should eq("/admin/topics")
    filters["q"].should eq("Delete target")
    filters["login_name"].should eq(author.login_name)
    filters["node_id"].should eq(node.id.to_s)
    filters["page"]?.should be_nil
    response.headers["Location"]?.should be_nil
    TopicQuery.new.id(topic.id).none?.should be_true
    TopicQuery.new.only_soft_deleted.id(topic.id).any?.should be_true
    CommentQuery.new.id(comment.id).publicly_visible_comments.none?.should be_true
    NotificationQuery.new.user_id(author.id).for_target(topic).kind(Notification::Kind::TopicDeleted).actor_id(admin.id).any?.should be_true

    headers = HTTP::Headers.new

    HTTP::Cookies.from_server_headers(response.headers).add_request_headers(headers)

    response = ApiClient.new.headers(Cookie: headers["Cookie"]).get(path)
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//div[contains(@class, 'flash-message--success')]").should_not be_nil
    document.xpath_node("//a[@href='/forum/#{topic.id}']").should be_nil
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("Delete target")
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq(author.login_name)
  end
end
