require "../../spec_helper"

describe Htmx::Search do
  it "searches topic titles and content, highlights safely, and excludes deleted topics" do
    user = UserFactory.create
    node = SaveNode.create!(name: "搜索", slug: "search", summary: "测试", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "Crystal 并发模型", content: "Ruby 通道实践 <img src=x onerror=alert(1)> 与消息传递。")
    deleted_topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "Crystal 已删除的主题", content: "Ruby 通道实践")
    DeleteTopic.delete!(deleted_topic)
    client = ApiClient.new

    ["并发模型", "通道实践", "Crystal Ruby"].each do |query|
      path = Htmx::Search.with(scope: "topics", q: query).path
      response = client.get("#{path}&backdoor_user_id=#{user.id}")

      response.status_code.should eq(200)
      response.body.should contain(%(href="#{Forum::Show.with(id: topic.id).path}"))
      response.body.should contain(%(class="keyword"))
      response.body.should_not contain("Crystal 已删除的主题")
      response.body.should_not contain("<img")
    end

    response = client.get("/htmx/search?scope=topics&q=a&backdoor_user_id=#{user.id}")
    response.status_code.should eq(200)
    response.body.should contain("请至少输入 2 个字符")

    response = client.get("/htmx/search?scope=unknown&q=Crystal&backdoor_user_id=#{user.id}")
    response.status_code.should eq(400)
    ApiClient.new.get("/htmx/search?scope=topics&q=Crystal").status_code.should eq(303)
  end

  it "uses the shared dialog for community pages and preserves document search" do
    user = UserFactory.create
    client = ApiClient.new
    forum = client.get("/forum?backdoor_user_id=#{user.id}")
    docs = client.get("/docs/index?backdoor_user_id=#{user.id}")

    forum.status_code.should eq(200)
    forum.body.should contain("搜索社区")
    forum.body.should contain(%(id="search_dialog"))
    forum.body.should contain(%(hx-get="#{Htmx::Search.with(scope: "topics").path}"))
    forum.body.should contain(%(hx-target="#search-results"))
    docs.status_code.should eq(200)
    docs.body.should contain("搜索文档")
    docs.body.should contain(%(hx-get="#{Htmx::Search.with(scope: "docs").path}"))

    response = client.get("/htmx/search?scope=docs&q=Crystal&backdoor_user_id=#{user.id}")
    response.status_code.should eq(200)
    response.body.should contain(%(href="/docs/index"))

    guest_forum = ApiClient.new.get("/forum")
    guest_forum.body.should_not contain("搜索社区")
    guest_forum.body.should_not contain(%(id="search_dialog"))
  end

  it "finds topic and document comments in their own scopes and links directly to each comment" do
    user = UserFactory.create
    node = SaveNode.create!(name: "Comments", slug: "comment-search", summary: "Search", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "A discussion", content: "No matching text")
    topic_section = CommentSectionQuery.new.topic_id(topic.id).first
    doc = SaveDoc.create!(path_index: "/docs/comment-search", content: "No matching text")
    doc_section = CommentSectionQuery.new.doc_id(doc.id).first
    topic_comment = CreateComment.create!(user_id: user.id, comment_section_id: topic_section.id, content: "评论检索 UniqueCommentNeedle <img src=x onerror=alert(1)>")
    doc_comment = CreateComment.create!(user_id: user.id, comment_section_id: doc_section.id, content: "评论检索 UniqueCommentNeedle document")

    {"topics" => {topic_comment, doc_comment}, "docs" => {doc_comment, topic_comment}}.each do |scope, (included, excluded)|
      response = ApiClient.new.get("/htmx/search?scope=#{scope}&q=UniqueCommentNeedle&backdoor_user_id=#{user.id}")
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node("//a[@href='/comments/#{included.id}']").should_not be_nil
      document.xpath_node("//a[@href='/comments/#{excluded.id}']").should be_nil
      response.body.should contain("class=\"keyword\"")
      response.body.should_not contain("<img")
    end
  end

  it "reads cached source titles without joining topics or documents in the comment search" do
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    user = UserFactory.create
    node = SaveNode.create!(name: "Cached titles", slug: "cached-search-titles", summary: "Search", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "Original source", content: "Body")
    section = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: user.id, comment_section_id: section.id, content: "CachedSourceNeedle")
    TopicQuery.new.id(topic.id).update(title: "Renamed source")
    query_count = Avram::Events::QueryEvent.logged_events.size

    response = ApiClient.new.get("/htmx/search?scope=topics&q=CachedSourceNeedle&backdoor_user_id=#{user.id}")
    queries = Avram::Events::QueryEvent.logged_events.skip(query_count).map(&.query)
    comment_sql = queries.find(&.includes?("pgroonga_snippet_html(comments.content")).not_nil!
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//a[@href='/comments/#{comment.id}']/strong").not_nil!.content.should eq("Renamed source中的评论")
    response.body.should contain("class=\"keyword\"")
    comment_sql.should contain("comment_sections.source_title")
    comment_sql.matches?(/\bJOIN\s+"?(?:topics|docs)"?\b/i).should be_false
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.logged_events.clear
  end

  it "excludes deleted, withdrawn and unavailable-target comments before applying the result limit" do
    user = UserFactory.create
    node = SaveNode.create!(name: "Visibility", slug: "search-visible", summary: "Search", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "Visible source", content: "Body")
    section = CommentSectionQuery.new.topic_id(topic.id).first
    visible = CreateComment.create!(user_id: user.id, comment_section_id: section.id, content: "VisibilityNeedle")
    deleted = CreateComment.create!(user_id: user.id, comment_section_id: section.id, content: "VisibilityNeedle deleted")
    DeleteComment.delete!(deleted)
    withdrawn = Array.new(App::DEFAULT_PER_PAGE + 1) do
      comment = CreateComment.create!(user_id: user.id, comment_section_id: section.id, content: "VisibilityNeedle withdrawn")
      SetCommentWithdrawal.run!(comment_id: comment.id, actor: user, withdrawn: true)
      comment
    end
    hidden_topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "Hidden source", content: "Body")
    hidden_section = CommentSectionQuery.new.topic_id(hidden_topic.id).first
    hidden = CreateComment.create!(user_id: user.id, comment_section_id: hidden_section.id, content: "VisibilityNeedle hidden")
    DeleteTopic.delete!(hidden_topic)

    response = ApiClient.new.get("/htmx/search?scope=topics&q=VisibilityNeedle&backdoor_user_id=#{user.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//a[@href='/comments/#{visible.id}']").should_not be_nil
    ([deleted, hidden] + withdrawn).each do |comment|
      document.xpath_node("//a[@href='/comments/#{comment.id}']").should be_nil
    end

    doc = SaveDoc.create!(path_index: "/docs/unavailable-search", content: "Doc")
    doc_section = CommentSectionQuery.new.doc_id(doc.id).first
    doc_comment = CreateComment.create!(user_id: user.id, comment_section_id: doc_section.id, content: "VisibilityNeedle")
    SaveDoc.update!(doc, content: nil)
    response = ApiClient.new.get("/htmx/search?scope=docs&q=VisibilityNeedle&backdoor_user_id=#{user.id}")
    XML.parse_html(response.body).xpath_node("//a[@href='/comments/#{doc_comment.id}']").should be_nil
  end

  it "uses two characters rather than bytes and accepts punctuation without interpolating it into SQL" do
    user = UserFactory.create
    client = ApiClient.new

    ["a", "中"].each do |query|
      response = client.get("#{Htmx::Search.with(scope: "topics", q: query).path}&backdoor_user_id=#{user.id}")
      response.status_code.should eq(200)
      response.body.should contain("请至少输入 2 个字符")
    end

    ["ab", "中文", "' $1 \\"].each do |query|
      response = client.get("#{Htmx::Search.with(scope: "topics", q: query).path}&backdoor_user_id=#{user.id}")
      response.status_code.should eq(200)
      response.body.should_not contain("请至少输入 2 个字符")
    end
  end

  it "shows bounded comment results with an explicit limit hint" do
    user = UserFactory.create
    node = SaveNode.create!(name: "Limit", slug: "search-limit", summary: "Search", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: user.id, node_id: node.id, title: "Source", content: "Body")
    section = CommentSectionQuery.new.topic_id(topic.id).first

    (App::DEFAULT_PER_PAGE + 1).times do |index|
      CreateComment.create!(user_id: user.id, comment_section_id: section.id, content: "LimitedCommentNeedle #{index}")
    end

    response = ApiClient.new.get("/htmx/search?scope=topics&q=LimitedCommentNeedle&backdoor_user_id=#{user.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_nodes("//a[starts-with(@href, '/comments/')]").size.should eq(App::DEFAULT_PER_PAGE)
    response.body.should contain("每组最多显示 #{App::DEFAULT_PER_PAGE} 条结果")
  end
end
