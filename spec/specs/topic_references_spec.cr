require "../spec_helper"
require "../../tasks/db/rebuild/topic_references"

private def reference_node : Node
  SaveNode.create!(name: "引用测试", slug: "references", summary: "引用测试", color: "#0284c7", position: 0)
end

private def reference_topic(author : User, node : Node, content : String = "正文") : Topic
  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "#{author.login_name} 的主题", content: content)
end

describe "Topic references" do
  it "links topic numbers only in visible non-code content and leaves handwritten links out of references" do
    source = <<-MARKDOWN
    参考#12，再次参考 #12，以及 [本站主题](/forum/13?page=2#comment-1)。

    \\#14、`#15`、[#18](https://example.com)、![#20](image.png)。

    ```text
    #16
    ```

    ```info
    #17
    ```

    <a href="https://example.com">#19</a>
    text <iframe>#21 <a href="/forum/22">不可见链接</a></iframe>

    https://example.com/forum/23
    MARKDOWN
    rendered = UserMarkdown.render(source)
    document = XML.parse_html(rendered[:html])

    rendered[:referenced_topic_ids].should eq(Set{12_i64})
    document.xpath_nodes("//a[@href='/forum/12']").size.should eq(2)
    document.xpath_node("//a[@href='/forum/13?page=2#comment-1']").not_nil!.content.should eq("本站主题")
    rendered[:html].should contain("#14")
    rendered[:html].should contain("<code>#15</code>")
    rendered[:html].should_not contain("TOPICREFERENCE")
    rendered[:html].should_not contain("href=\"/forum/14\"")
    rendered[:html].should_not contain("href=\"/forum/18\"")
    rendered[:html].should_not contain("不可见链接")
  end

  it "keeps same-site absolute links ordinary and restores oversized IDs without leaking placeholders" do
    base = Lucky::RouteHelper.settings.base_uri
    huge = "999999999999999999999999999999999999"
    rendered = UserMarkdown.render("[本站](#{base}/forum/24?node=general) #25 ##{huge} #26")

    rendered[:referenced_topic_ids].should eq(Set{25_i64, 26_i64})
    XML.parse_html(rendered[:html]).xpath_node("//a[@href='#{base}/forum/24?node=general']").not_nil!.content.should eq("本站")
    rendered[:html].should contain("##{huge}")
    rendered[:html].should_not contain("TOPICREFERENCE")
  end

  it "handles mentions and references together without collecting sanitized or excluded content" do
    source = <<-MARKDOWN
    @visible_user 参考 #123。

    `@code_user #124`、[@link_user #125](/forum/126)、![@image_user #127](image.png)。

    ```info
    @info_user #128
    ```

    <code>@raw_user #129</code>
    text <iframe>@hidden_user #130</iframe>
    MARKDOWN
    rendered = UserMarkdown.render(source)

    rendered[:mentions].should eq(["visible_user"])
    rendered[:referenced_topic_ids].should eq(Set{123_i64})
    rendered[:html].should contain("href=\"/forum/123\"")
    rendered[:html].should contain("href=\"/forum/126\"")
    rendered[:html].should contain("#128")
    rendered[:html].should_not contain("hidden_user")
    rendered[:html].should_not contain("#130")
    rendered[:html].should_not contain("TOPICREFERENCE")
    rendered[:html].should_not contain("USERMENTION")
  end

  it "respects odd and even backslashes before references without mentions" do
    (0..5).each do |count|
      source = "参考 #{"\\" * count}#123。"
      rendered = UserMarkdown.render(source)
      document = XML.parse_html(rendered[:html])

      if count.odd?
        rendered[:referenced_topic_ids].should be_empty
        rendered[:html].should_not contain("href=\"/forum/123\"")
      else
        rendered[:referenced_topic_ids].should eq(Set{123_i64})
        rendered[:html].should contain("href=\"/forum/123\"")
      end

      document.xpath_node("//p").not_nil!.content.should eq("参考 #{"\\" * (count // 2)}#123。")
      rendered[:html].should_not contain("TOPICREFERENCE")
    end
  end

  it "does not create relationships or notifications for handwritten links" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node, "[相关主题](/forum/#{target.id})")

    source.content_html.not_nil!.should contain("href=\"/forum/#{target.id}\"")
    TopicReferenceQuery.new.any?.should be_false
    NotificationQuery.new.user_id(owner.id).any?.should be_false

    source = UpdateTopic.update!(source, content: "参考 ##{target.id}", actor_id: source.user_id)

    TopicReferenceQuery.new.topic_id(target.id).select_count.should eq(1)
    NotificationQuery.new.user_id(owner.id).select_count.should eq(1)

    UpdateTopic.update!(source, content: "[相关主题](/forum/#{target.id})", actor_id: source.user_id)

    TopicReferenceQuery.new.any?.should be_false
    NotificationQuery.new.user_id(owner.id).select_count.should eq(1)
  end

  it "stores one relationship per source and target, sends one notification, and synchronizes body edits" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node, "参考 ##{target.id}，再次参考 ##{target.id}")
    reference = TopicReferenceQuery.new.topic_id(target.id).first
    notice = NotificationQuery.new.user_id(owner.id).first

    TopicReferenceQuery.new.select_count.should eq(1)
    reference.source_topic_id.should eq(source.id)
    reference.source_comment_id.should be_nil
    notice.kind.should eq(Notification::Kind::TopicReferenced)
    notice.actor_id.should eq(author.id)
    notice.url.should eq("/forum/#{source.id}")
    owner.reload.unread_notifications_count.should eq(1)

    source = UpdateTopic.update!(source, content: "补充说明 ##{target.id}", actor_id: source.user_id)

    TopicReferenceQuery.new.topic_id(target.id).first.id.should eq(reference.id)
    NotificationQuery.new.user_id(owner.id).select_count.should eq(1)

    source = UpdateTopic.update!(source, content: "移除引用", actor_id: source.user_id)

    TopicReferenceQuery.new.topic_id(target.id).any?.should be_false

    UpdateTopic.update!(source, content: "重新引用 ##{target.id}", actor_id: source.user_id)

    TopicReferenceQuery.new.topic_id(target.id).select_count.should eq(1)
    NotificationQuery.new.user_id(owner.id).select_count.should eq(1)
  end

  it "lets explicit mentions override reference and follow notifications for the same recipient" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)

    SaveUserFollow.create!(followed_user_id: author.id, follower_id: owner.id)

    source = reference_topic(author, node, "参考 ##{target.id} @#{owner.login_name}")
    notices = NotificationQuery.new.user_id(owner.id).for_target(source).results

    notices.size.should eq(1)
    notices.first.kind.should eq(Notification::Kind::Mention)
    TopicReferenceQuery.new.topic_id(target.id).select_count.should eq(1)
  end

  it "updates comment references on edits and creates backlinks and notifications from document comments" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node)
    comment = CreateRootComment.run!(comment_section: CommentSectionQuery.new.topic_id(source.id).first, user_id: author.id, content: "Original comment").not_nil!

    comment = UpdateComment.update!(comment, content: "Added ##{target.id}", actor_id: author.id)

    TopicReferenceQuery.new.source_comment_id(comment.id).topic_id(target.id).select_count.should eq(1)
    TopicReferenceQuery.new.source_comment_id(comment.id).first.source_topic_id.should be_nil
    NotificationQuery.new.user_id(owner.id).kind(Notification::Kind::TopicReferenced).select_count.should eq(1)

    UpdateComment.update!(comment, content: "Removed reference", actor_id: author.id)

    TopicReferenceQuery.new.source_comment_id(comment.id).any?.should be_false

    doc = SaveDoc.create!(path_index: "/docs/reference-test", content: "Document")
    document_comment = CreateComment.create!(user_id: author.id, comment_section_id: doc.comment_section!.not_nil!.id, content: "##{target.id}")

    document_comment.content_html.not_nil!.should contain("href=\"/forum/#{target.id}\"")
    reference = TopicReferenceQuery.new.source_comment_id(document_comment.id).first
    notification = NotificationQuery.new.user_id(owner.id).comment_id(document_comment.id).first

    reference.topic_id.should eq(target.id)
    reference.source_topic_id.should be_nil
    notification.topic_id.should be_nil
    notification.kind.topic_referenced?.should be_true
    notification.url.should eq(Comments::Show.with(id: document_comment.id).path)
    NotificationQuery.new.user_id(owner.id).kind(Notification::Kind::TopicReferenced).select_count.should eq(2)
  end

  it "requires exactly one direct source in the database" do
    author = UserFactory.create
    node = reference_node
    target = reference_topic(author, node)
    source = reference_topic(author, node)
    comment = CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(source.id).first.id, content: "Comment")

    AppDatabase.transaction do
      [{nil, nil}, {source.id, comment.id}].each do |source_topic_id, source_comment_id|
        AppDatabase.exec "SAVEPOINT invalid_reference_source"

        error = expect_raises(PQ::PQError) do
          AppDatabase.exec(
            <<-SQL,
              INSERT INTO topic_references (topic_id, source_topic_id, source_comment_id, created_at, updated_at)
              VALUES ($1, $2, $3, NOW(), NOW())
              SQL
            target.id,
            source_topic_id,
            source_comment_id
          )
        end

        AppDatabase.exec "ROLLBACK TO SAVEPOINT invalid_reference_source"
        AppDatabase.exec "RELEASE SAVEPOINT invalid_reference_source"
        error.message.to_s.should contain("topic_references_source_topic_id_source_comment_id_check")
      end

      TopicReferenceQuery.new.any?.should be_false
      AppDatabase.rollback
    end
  end

  it "uses document comment visibility and renders a generic source label with a comment link" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    doc = SaveDoc.create!(path_index: "/docs/reference-visibility", content: "Document body")
    comment = CreateComment.create!(user_id: author.id, comment_section_id: doc.comment_section!.not_nil!.id, content: "##{target.id}")
    query = TopicReferenceQuery.new.topic_id(target.id).publicly_visible

    query.select_count.should eq(1)

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      {"zh-CN" => "在评论", "en" => "in comment"}.each do |locale, label|
        response = client.get("/forum/#{target.id}?locale=#{locale}")
        document = XML.parse_html(response.body)
        link = document.xpath_node("//section[@id='forum-content']//a[@href='/comments/#{comment.id}']").not_nil!

        response.status_code.should eq(200)
        link.content.should eq("##{comment.id}")
        link.parent.not_nil!.content.should contain(label)
        link.parent.not_nil!.content.should contain(author.nickname)
      end
    end

    SetCommentWithdrawal.run!(comment_id: comment.id, actor: author, withdrawn: true)

    query.select_count.should eq(0)

    SetCommentWithdrawal.run!(comment_id: comment.id, actor: author, withdrawn: false)

    query.select_count.should eq(1)

    doc = SaveDoc.update!(doc, content: nil)

    query.select_count.should eq(0)

    SaveDoc.update!(doc, content: "Document restored")

    query.select_count.should eq(1)

    DeleteComment.delete!(comment)

    query.select_count.should eq(0)

    RestoreComment.run!(deleted_comment: CommentQuery.new.only_soft_deleted.id(comment.id).first)

    query.select_count.should eq(1)
  end

  it "lets document comment mentions override reference notifications for the same recipient" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    doc = SaveDoc.create!(path_index: "/docs/reference-mention", content: "Document body")
    comment = CreateComment.create!(
      user_id: author.id,
      comment_section_id: doc.comment_section!.not_nil!.id,
      content: "##{target.id} @#{owner.login_name}"
    )
    notifications = NotificationQuery.new.user_id(owner.id).for_target(comment).results

    notifications.size.should eq(1)
    notifications.first.kind.mention?.should be_true
    TopicReferenceQuery.new.source_comment_id(comment.id).topic_id(target.id).select_count.should eq(1)
  end

  it "ignores missing, deleted and same-thread targets and never notifies the referencing author" do
    author = UserFactory.create
    node = reference_node
    own_target = reference_topic(author, node)
    deleted_target = reference_topic(author, node)

    DeleteTopic.delete!(deleted_target)

    source = reference_topic(author, node, "##{own_target.id} ##{deleted_target.id} #9223372036854775807")

    UpdateTopic.update!(source, content: "引用自己 ##{source.id}，以及自己的其他主题 ##{own_target.id}", actor_id: source.user_id)

    TopicReferenceQuery.new.select_count.should eq(1)
    TopicReferenceQuery.new.first.topic_id.should eq(own_target.id)
    NotificationQuery.new.any?.should be_false

    comment = CreateRootComment.run!(comment_section: CommentSectionQuery.new.topic_id(source.id).first, user_id: author.id, content: "##{source.id}").not_nil!

    TopicReferenceQuery.new.source_comment_id(comment.id).any?.should be_false
  end

  it "tracks root and nested comment references, hides withdrawn or deleted sources, and restores their visibility" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node)
    root = CreateRootComment.run!(comment_section: CommentSectionQuery.new.topic_id(source.id).first, user_id: author.id, content: "##{target.id}").not_nil!
    child = CreateCommentReply.run!(parent: root, user_id: author.id, content: "##{target.id}").not_nil!
    query = TopicReferenceQuery.new.topic_id(target.id).publicly_visible
    notifications = NotificationQuery.new.user_id(owner.id).kind(Notification::Kind::TopicReferenced).results

    query.select_count.should eq(2)
    TopicReferenceQuery.new.topic_id(target.id).all?(&.source_topic_id.nil?).should be_true
    notifications.map(&.comment_id.not_nil!).sort.should eq([root.id, child.id])
    notifications.map(&.url).sort.should eq(["/comments/#{root.id}", "/comments/#{child.id}"].sort)

    SetCommentWithdrawal.run!(comment_id: root.id, actor: author, withdrawn: true)

    query.select_count.should eq(1)

    SetCommentWithdrawal.run!(comment_id: root.id, actor: author, withdrawn: false)

    query.select_count.should eq(2)
    DeleteComment.delete!(child)
    query.select_count.should eq(1)
    RestoreComment.run!(deleted_comment: CommentQuery.new.only_soft_deleted.id(child.id).first)
    query.select_count.should eq(2)

    DeleteTopic.delete!(source)

    query.select_count.should eq(0)
    TopicReferenceQuery.new.topic_id(target.id).select_count.should eq(2)
  end

  it "does not fetch reference records when a topic has no backlinks" do
    topic = reference_topic(UserFactory.create, reference_node)
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      Avram::Events::QueryEvent.clear_logged_events
      response = client.get("/forum/#{topic.id}?locale=zh-CN")
      queries = Avram::Events::QueryEvent.logged_events.map(&.query)

      response.status_code.should eq(200)
      XML.parse_html(response.body).xpath_node("//section[h2[contains(., '被引用')]]").should be_nil
      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM topic_references") && !sql.includes?("COUNT(") }.should eq(0)
    end
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "renders backlink authors and source links on complete pages and HTMX responses" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node, "##{target.id}")
    root = CreateRootComment.run!(comment_section: CommentSectionQuery.new.topic_id(source.id).first, user_id: author.id, content: "##{target.id}").not_nil!

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      response = client.get("/forum/#{target.id}?locale=zh-CN")
      document = XML.parse_html(response.body)
      section = document.xpath_node("//section[h2[contains(., '被引用')]]").not_nil!

      response.status_code.should eq(200)
      section.xpath_nodes(".//li").size.should eq(2)
      section.content.should contain(author.nickname)
      section.content.should contain("引用了本主题")
      section.xpath_node(".//a[@href='/forum/#{source.id}']").should_not be_nil
      section.xpath_node(".//a[@href='/comments/#{root.id}']").not_nil!.content.should eq("##{root.id}")
    end

    response = ApiClient.new.get("/notifications?locale=en&backdoor_user_id=#{owner.id}")

    response.body.should contain("referenced your topic")
  end

  it "rolls back reference relationships and notifications together with an unsuccessful save" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node)

    operation = UpdateTopic.new(source, title: "x" * (Topic::MAX_TITLE_LENGTH + 1), content: "##{target.id}", actor_id: source.user_id)

    operation.save.should be_false

    operation.saved?.should be_false
    TopicReferenceQuery.new.any?.should be_false
    NotificationQuery.new.user_id(owner.id).any?.should be_false
    TopicQuery.find(source.id).content.should eq("正文")

    AppDatabase.transaction do
      UpdateTopic.update!(source, content: "##{target.id}", actor_id: source.user_id)
      TopicReferenceQuery.new.select_count.should eq(1)
      NotificationQuery.new.user_id(owner.id).select_count.should eq(1)

      AppDatabase.rollback
    end

    TopicReferenceQuery.new.any?.should be_false
    NotificationQuery.new.user_id(owner.id).any?.should be_false
  end

  it "paginates backlink sources without losing full-page support" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    sources = Array.new(App::DEFAULT_PER_PAGE + 1) do
      reference_topic(author, node, "##{target.id}")
    end

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      response = client.get("/forum/#{target.id}?locale=zh-CN")
      section = XML.parse_html(response.body).xpath_node("//section[h2[contains(., '被引用')]]").not_nil!

      response.status_code.should eq(200)
      section.xpath_nodes(".//li").size.should eq(App::DEFAULT_PER_PAGE)
      section.xpath_node(".//a[@href='/forum/#{sources.first.id}']").should be_nil

      response = client.get("/forum/#{target.id}?page=2&locale=zh-CN")
      section = XML.parse_html(response.body).xpath_node("//section[h2[contains(., '被引用')]]").not_nil!

      response.status_code.should eq(200)
      section.xpath_nodes(".//li").size.should eq(1)
      section.xpath_node(".//a[@href='/forum/#{sources.first.id}']").should_not be_nil
    end
  end

  it "preloads comment sections once per rebuild batch instead of loading each comment's section" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node)
    thread = CommentSectionQuery.new.topic_id(source.id).first
    comments = Array.new(3) do
      CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Old comment")
    end

    CommentQuery.new.id.in(comments.map(&.id)).update(content: "##{target.id}")

    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    Avram::Events::QueryEvent.clear_logged_events

    Avram.temp_config(lazy_load_enabled: false) do
      Db::Rebuild::TopicReferences.new.call
    end

    queries = Avram::Events::QueryEvent.logged_events.map(&.query)

    queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
    TopicReferenceQuery.new.topic_id(target.id).select_count.should eq(3)
    NotificationQuery.new.user_id(owner.id).any?.should be_false
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "rebuilds old content idempotently without sending notifications or changing edit timestamps" do
    author = UserFactory.create
    owner = UserFactory.create
    node = reference_node
    target = reference_topic(owner, node)
    source = reference_topic(author, node)
    original_updated_at = source.updated_at

    TopicQuery.new.id(source.id).update(content: "##{target.id}", updated_at: original_updated_at)

    2.times { Db::Rebuild::TopicReferences.new.call }

    TopicReferenceQuery.new.topic_id(target.id).select_count.should eq(1)
    TopicQuery.find(source.id).updated_at.should eq(original_updated_at)
    TopicQuery.find(source.id).edited_at.should be_nil
    TopicQuery.find(source.id).content_html.not_nil!.should contain("href=\"/forum/#{target.id}\"")
    NotificationQuery.new.user_id(owner.id).any?.should be_false
  end
end
