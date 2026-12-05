require "../spec_helper"

private def create_topic_for_status_changes(author : User) : Topic
  node = SaveNode.create!(name: "Status", slug: "status", summary: "Topic status", color: "#16a34a", position: 0)

  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Status topic", content: "Topic body")
end

describe "Topic status" do
  around_each do |example|
    previous_email = User.super_admin_email
    User.super_admin_email = "topic-status-admin@example.com"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      example.run
    end
  ensure
    if previous_email
      User.super_admin_email = previous_email
    end
  end

  it "allows authors to close and reopen their own topics without changing activity, counters, notifications or unread positions" do
    author = UserFactory.create
    reader = UserFactory.create
    topic = create_topic_for_status_changes(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first

    CreateRootComment.run!(comment_section: thread, user_id: author.id, content: "Existing reply")
    SaveTopicFollow.create!(topic_id: topic.id, follower_id: reader.id)

    original = topic.reload
    notifications_count = NotificationQuery.new.select_count
    read = TopicReadQuery.new.topic_id(topic.id).user_id(author.id).first
    closed = SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed).not_nil!

    closed.closed?.should be_true
    closed.closed_at.should_not be_nil
    closed.closed_by_id.should eq(author.id)
    closed.can_reopen?(author).should be_true

    repeated = SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed).not_nil!

    repeated.closed_at.should eq(closed.closed_at)
    repeated.closed_by_id.should eq(author.id)

    reopened = SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :open).not_nil!

    reopened.closed?.should be_false
    reopened.closed_at.should be_nil
    reopened.closed_by_id.should be_nil
    reopened.can_reopen?(author).should be_false

    SetTopicStatus.run(topic_id: topic.id, actor: author, status: :open) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(SetTopicStatus::RejectionReason::Forbidden)
    end

    topic.reload.closed?.should be_false
    reopened.content.should eq(original.content)
    reopened.content_html.should eq(original.content_html)
    reopened.edited_at.should eq(original.edited_at)
    reopened.last_active_at.should eq(original.last_active_at)
    reopened.last_reply_id.should eq(original.last_reply_id)
    reopened.replies_count.should eq(original.replies_count)
    reopened.view_count.should eq(original.view_count)
    NodeQuery.find(reopened.node_id).topics_count.should eq(1)
    Space::BaseQuery.find(reopened.space_id).topics_count.should eq(1)
    thread.reload.root_comments_count.should eq(1)
    NotificationQuery.new.select_count.should eq(notifications_count)
    read.reload.last_read_reply_id.should eq(read.last_read_reply_id)
    read.reload.last_read_at.should eq(read.last_read_at)
    TopicQuery.new.id(topic.id).unread_by(reader.id).any?.should be_true
  end

  it "does not let authors reopen admin-closed topics or replace the closing user by closing them again" do
    author = UserFactory.create
    admin = UserFactory.create &.email("topic-status-admin@example.com")
    stranger = UserFactory.create
    topic = create_topic_for_status_changes(author)
    closed = SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :closed).not_nil!

    closed.can_reopen?(author).should be_false
    closed.can_reopen?(admin).should be_true

    {author, stranger}.each do |actor|
      SetTopicStatus.run(topic_id: topic.id, actor: actor, status: :open) do |operation, result|
        result.should be_nil
        operation.rejection_reason.should eq(SetTopicStatus::RejectionReason::Forbidden)
      end
    end

    repeated = SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed).not_nil!

    repeated.closed_at.should eq(closed.closed_at)
    repeated.closed_by_id.should eq(admin.id)
    topic.reload.closed_by_id.should eq(admin.id)

    SetTopicStatus.run(topic_id: topic.id, actor: stranger, status: :closed) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(SetTopicStatus::RejectionReason::Forbidden)
    end

    SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :open).not_nil!.closed?.should be_false

    SetTopicStatus.run(topic_id: topic.id, actor: stranger, status: :closed) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(SetTopicStatus::RejectionReason::Forbidden)
    end

    topic.reload.closed?.should be_false

    closed_by_author = SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed).not_nil!

    closed_by_author.closed?.should be_true
    closed_by_author.closed_by_id.should eq(author.id)
    SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :open).not_nil!.closed?.should be_false
  end

  it "uses the requested status and signed-in actor, and returns partials only on success" do
    author = UserFactory.create
    admin = UserFactory.create &.email("topic-status-admin@example.com")
    other = UserFactory.create
    topic = create_topic_for_status_changes(author)
    client = ApiClient.new
    response = client.post(
      "/forum/#{topic.id}/status?backdoor_user_id=#{author.id}",
      closed: false,
      status: "closed",
      closed_by_id: admin.id
    )

    response.status_code.should eq(200)
    response.headers["HX-Refresh"]?.should be_nil
    XML.parse_html(response.body).xpath_node("//hx-partial[@hx-target='#topic-#{topic.id}-status-button']").should_not be_nil
    response.headers["HX-Push-Url"]?.should be_nil
    response.headers["HX-Redirect"]?.should be_nil
    topic.reload.closed_by_id.should eq(author.id)

    closed_at = topic.reload.closed_at
    response = client.post("/forum/#{topic.id}/status?backdoor_user_id=#{author.id}", status: "closed")

    response.status_code.should eq(200)
    topic.reload.closed_at.should eq(closed_at)
    topic.reload.closed_by_id.should eq(author.id)

    response = client.post(
      "/forum/#{topic.id}/status?backdoor_user_id=#{author.id}",
      closed: true,
      status: "open"
    )

    response.status_code.should eq(200)
    response.headers["HX-Refresh"]?.should be_nil
    XML.parse_html(response.body).xpath_node("//hx-partial[@hx-target='#topic-#{topic.id}-reply-form']//form").should_not be_nil
    topic.reload.closed?.should be_false

    client.post("/forum/#{topic.id}/status?backdoor_user_id=#{admin.id}", status: "closed").status_code.should eq(200)

    {author, other}.each do |actor|
      response = client.post("/forum/#{topic.id}/status?backdoor_user_id=#{actor.id}", status: "open")

      response.status_code.should eq(403)
      response.headers["HX-Refresh"]?.should be_nil
      topic.reload.closed_by_id.should eq(admin.id)
    end

    client.post("/forum/#{topic.id}/status?backdoor_user_id=#{admin.id}", status: "open").status_code.should eq(200)

    response = client.post("/forum/#{topic.id}/status?backdoor_user_id=#{other.id}", status: "closed")

    response.status_code.should eq(403)
    response.headers["HX-Refresh"]?.should be_nil
    topic.reload.closed?.should be_false
  end

  it "updates only status controls and the reply form without reloading existing comments" do
    author = UserFactory.create
    topic = create_topic_for_status_changes(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateRootComment.run!(comment_section: thread, user_id: author.id, content: "Keep this root comment")
    child = CreateCommentReply.run!(parent: root, user_id: author.id, content: "Keep this expanded reply")
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    view_count = topic.reload.view_count

    {"closed" => "主题已关闭", "open" => "主题已重新开放"}.each do |status, message|
      response = client.post("/forum/#{topic.id}/status?backdoor_user_id=#{author.id}&locale=zh-CN", status: status)
      document = XML.parse_html(response.body)
      partials = document.xpath_nodes("//hx-partial")
      reply_form = document.xpath_node("//hx-partial[@hx-target='#topic-#{topic.id}-reply-form']").not_nil!
      next_status = status == "closed" ? "open" : "closed"
      button_path = Forum::UpdateStatus.with(id: topic.id, status: next_status).path

      response.status_code.should eq(200)
      response.headers["HX-Refresh"]?.should be_nil
      response.headers["HX-Push-Url"]?.should be_nil
      response.headers["HX-Redirect"]?.should be_nil
      response.headers["HX-Location"]?.should be_nil
      response.headers["X-Draft-Saved"]?.should be_nil
      response.headers["Location"]?.should be_nil
      partials.map(&.["hx-target"]).should eq([
        "#topic-#{topic.id}-status-button",
        "#topic-#{topic.id}-reply-form",
        "#page-flash",
      ])
      partials.each do |partial|
        partial["hx-swap"].should contain("show:none")
      end

      document.xpath_node("//hx-partial[@hx-target='#topic-#{topic.id}-status-button']//button[@hx-post='#{button_path}']").should_not be_nil
      document.xpath_node("//hx-partial[@hx-target='#topic-#{topic.id}-status']").should be_nil
      document.xpath_node("//*[@id='topic-#{topic.id}-status-button']").not_nil!["data-topic-status"].should eq(status)
      document.xpath_node("//hx-partial[@hx-target='#page-flash']//*[@flow-id='flash']").not_nil!.content.should eq(message)
      document.xpath_nodes("//article | //h1 | //*[@id='comments'] | //*[@id='comment-#{root.id}-replies']").should be_empty
      response.body.should_not contain(root.content)
      response.body.should_not contain(child.content)

      if status == "closed"
        reply_form.xpath_node(".//*[@data-topic-closed]").should_not be_nil
        reply_form.xpath_node(".//form | .//textarea").should be_nil
      else
        reply_form.xpath_node(".//*[@data-topic-closed]").should be_nil
        reply_form.xpath_node(".//form").not_nil!["data-draft-key"].should eq("#{author.id}:comment_section:#{thread.id}")
        reply_form.xpath_node(".//textarea").should_not be_nil
      end
    end

    topic.reload.view_count.should eq(view_count)
    CommentQuery.new.select_count.should eq(2)
    root.reload.descendants_count.should eq(1)
  end

  it "does not reopen a topic when its old close button is used after an admin closes it" do
    author = UserFactory.create
    admin = UserFactory.create &.email("topic-status-admin@example.com")
    topic = create_topic_for_status_changes(author)
    client = ApiClient.new
    page = client.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}")
    close_path = Forum::UpdateStatus.with(id: topic.id, status: "closed").path
    old_button = XML.parse_html(page.body).xpath_node("//button[@hx-post='#{close_path}']").not_nil!
    closed = SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :closed).not_nil!
    response = client.post("#{old_button["hx-post"]}&backdoor_user_id=#{author.id}")

    response.status_code.should eq(200)
    topic.reload.closed?.should be_true
    topic.reload.closed_at.should eq(closed.closed_at)
    topic.reload.closed_by_id.should eq(admin.id)
    topic.reload.can_reopen?(author).should be_false
    XML.parse_html(response.body).xpath_node("//*[@id='topic-#{topic.id}-status-button']/button").should be_nil
  end

  it "rejects unavailable targets and requires sign-in" do
    author = UserFactory.create
    topic = create_topic_for_status_changes(author)

    DeleteTopic.delete!(topic)

    expect_raises(Avram::RecordNotFoundError) do
      SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed)
    end

    ApiClient.new.post("/forum/#{topic.id}/status?backdoor_user_id=#{author.id}", status: "closed").status_code.should eq(404)
    ApiClient.new.post("/forum/0/status?backdoor_user_id=#{author.id}", status: "closed").status_code.should eq(404)
    ApiClient.new.headers("HX-Request-Type": "partial").post("/forum/#{topic.id}/status", status: "closed").status_code.should eq(401)
  end

  it "rejects invalid or missing status without changing the topic" do
    author = UserFactory.create
    topic = create_topic_for_status_changes(author)
    client = ApiClient.new
    path = "/forum/#{topic.id}/status?backdoor_user_id=#{author.id}"

    SetTopicStatus.run(topic_id: topic.id, actor: author, status: :archived) do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(SetTopicStatus::RejectionReason::InvalidStatus)
    end

    {"archived", "true", ""}.each do |status|
      response = client.post(path, status: status)

      response.status_code.should eq(400)
      response.headers["HX-Refresh"]?.should be_nil
    end

    client.post(path).status_code.should eq(400)
    topic.reload.closed_at.should be_nil
    topic.reload.closed_by_id.should be_nil
  end

  it "rejects old root and nested reply forms for all users without clearing drafts or writing records" do
    author = UserFactory.create
    admin = UserFactory.create &.email("topic-status-admin@example.com")
    topic = create_topic_for_status_changes(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateRootComment.run!(comment_section: thread, user_id: author.id, content: "Root")
    child = CreateCommentReply.run!(parent: root, user_id: author.id, content: "Child")
    client = ApiClient.new

    TopicQuery.find(thread.topic_id.not_nil!).closed?.should be_false
    client.get("/htmx/comments/new?id=#{child.id}&backdoor_user_id=#{author.id}").status_code.should eq(200)
    SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :closed)

    notifications_count = NotificationQuery.new.select_count
    last_reply_id = topic.reload.last_reply_id

    {author, admin}.each do |actor|
      response = client.post(
        "/htmx/comments?backdoor_user_id=#{actor.id}",
        comment_section_id: thread.id,
        content: "Unsaved root draft"
      )

      response.status_code.should eq(409)
      response.headers["X-Error-Code"].should eq("topic_closed")
      response.headers["X-Draft-Saved"]?.should be_nil

      response = client.post(
        "/htmx/comments/#{child.id}/replies?backdoor_user_id=#{actor.id}",
        content: "Unsaved reply draft"
      )

      response.status_code.should eq(409)
      response.headers["X-Error-Code"].should eq("topic_closed")
      response.headers["X-Draft-Saved"]?.should be_nil

      response = client.get("/htmx/comments/new?id=#{root.id}&backdoor_user_id=#{actor.id}")

      response.status_code.should eq(409)
      response.headers["X-Error-Code"].should eq("topic_closed")
    end

    CreateRootComment.run(comment_section: thread, user_id: author.id, content: "Root") do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(CreateRootComment::RejectionReason::TopicClosed)
    end

    CreateCommentReply.run(parent: child, user_id: author.id, content: "Reply") do |operation, result|
      result.should be_nil
      operation.rejection_reason.should eq(CreateCommentReply::RejectionReason::TopicClosed)
    end

    CommentQuery.new.select_count.should eq(2)
    thread.reload.root_comments_count.should eq(1)
    root.reload.descendants_count.should eq(1)
    topic.reload.last_reply_id.should eq(last_reply_id)
    NotificationQuery.new.select_count.should eq(notifications_count)

    SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :open)

    client.post("/htmx/comments?backdoor_user_id=#{author.id}", comment_section_id: thread.id, content: "New root").status_code.should eq(200)
    client.post("/htmx/comments/#{child.id}/replies?backdoor_user_id=#{author.id}", content: "New reply").status_code.should eq(200)
    CommentQuery.new.select_count.should eq(4)
  end

  it "shows closed topics without hiding existing comments and sends the explicit target status" do
    author = UserFactory.create
    admin = UserFactory.create &.email("topic-status-admin@example.com")
    reader = UserFactory.create
    topic = create_topic_for_status_changes(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateRootComment.run!(comment_section: thread, user_id: author.id, content: "Existing root")
    close_path = Forum::UpdateStatus.with(id: topic.id, status: "closed").path
    reopen_path = Forum::UpdateStatus.with(id: topic.id, status: "open").path
    response = ApiClient.new.get("/forum/#{topic.id}?backdoor_user_id=#{author.id}")
    open_document = XML.parse_html(response.body)
    close_button = open_document.xpath_node("//button[@hx-post='#{close_path}']").not_nil!

    close_button["class"].should eq("icon-action-button")
    close_button.xpath_node("./img").not_nil!["src"].should contain("/svgs/actions/lock")
    close_button.xpath_node("./img").not_nil!["src"].should_not contain("/svgs/actions/locked")
    close_button.xpath_node("./img").not_nil!["class"].should eq("icon-action-image")
    open_document.xpath_node("//*[@data-topic-closed]").should be_nil

    SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed)

    {"zh-CN" => {"已关闭", "重开主题", "不再接受新的回复"}, "en" => {"Closed", "Reopen topic", "no longer accepts new replies"}}.each do |locale, labels|
      response = ApiClient.new.get("/forum/#{topic.id}?locale=#{locale}&backdoor_user_id=#{author.id}")
      document = XML.parse_html(response.body)
      comment_section = document.xpath_node("//section[@id='form_with_comments']").not_nil!

      response.status_code.should eq(200)
      comment_section["class"].should contain("[&:has([data-topic-closed])_[data-comment-reply]]:hidden")
      comment_section.xpath_node(".//*[@data-topic-closed]").should_not be_nil
      comment_section.xpath_node("./div[@id='comments']").should_not be_nil
      comment_section.xpath_node(".//form").should be_nil
      comment_section.content.should contain(labels[2])
      comment_section.xpath_node(".//time").not_nil!["datetime"].should eq(topic.reload.closed_at.not_nil!.to_rfc3339)
      reopen_button = document.xpath_node("//button[@hx-post='#{reopen_path}']").not_nil!

      reopen_button.content.strip.should be_empty
      reopen_button["title"].should eq(labels[1])
      reopen_button["class"].should eq(close_button["class"])
      reopen_button.xpath_node("./img").not_nil!["alt"].should eq(labels[1])
      reopen_button.xpath_node("./img").not_nil!["src"].should contain("/svgs/actions/locked")
      reopen_button.xpath_node("./img").not_nil!["src"].should_not eq(close_button.xpath_node("./img").not_nil!["src"])
      reopen_button.xpath_node("./img").not_nil!["class"].should eq("icon-action-image")

      response = ApiClient.new.get("/forum?locale=#{locale}")
      item = XML.parse_html(response.body).xpath_node("//article[.//h2/a[@href='/forum/#{topic.id}?following=false&only_show_unread=false&order_by=desc']]").not_nil!

      item.content.should contain(labels[0])
    end

    response = ApiClient.new.get("/htmx/comments?comment_section_id=#{thread.id}&backdoor_user_id=#{author.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//*[@id='comment-#{root.id}']").should_not be_nil
    document.xpath_node("//button[@data-comment-reply][@hx-get]").should_not be_nil
    ApiClient.new.get("/comments/#{root.id}").status_code.should eq(303)
    CommentQuery.new.id(root.id).publicly_visible_comments.any?.should be_true

    SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :open)
    SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :closed)

    {author, reader}.each do |viewer|
      response = ApiClient.new.get("/forum/#{topic.id}?backdoor_user_id=#{viewer.id}")
      document = XML.parse_html(response.body)

      document.xpath_node("//button[@hx-post='#{close_path}']").should be_nil
      document.xpath_node("//button[@hx-post='#{reopen_path}']").should be_nil
    end

    response = ApiClient.new.get("/admin/topics?q=Status&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)
    row = document.xpath_node("//tbody/tr[td/a[@href='/forum/#{topic.id}']]").not_nil!

    row.xpath_nodes("./td").size.should eq(7)
    row["class"].should contain("has-[[data-topic-status=closed]]:bg-gray-100")
    row.xpath_node(".//*[@id='topic-#{topic.id}-status-button']").not_nil!["data-topic-status"].should eq("closed")
    row.xpath_node(".//*[@id='topic-#{topic.id}-status']").should be_nil
    row.xpath_node(".//button[@hx-post='#{reopen_path}']").not_nil!["hx-swap"].should eq("none")
  end

  it "continues to allow topic editing, comment editing, reactions, withdrawal, restoration and deletion" do
    author = UserFactory.create
    admin = UserFactory.create &.email("topic-status-admin@example.com")
    topic = create_topic_for_status_changes(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateRootComment.run!(comment_section: thread, user_id: author.id, content: "Existing comment")

    SetTopicStatus.run!(topic_id: topic.id, actor: admin, status: :closed)

    client = ApiClient.new
    response = client.put(
      "/forum/#{topic.id}?backdoor_user_id=#{author.id}",
      topic: {title: "Edited closed topic", node_id: topic.node_id, closed_at: "", closed_by_id: author.id},
      content: "Edited body"
    )

    response.status_code.should eq(200)
    topic.reload.closed?.should be_true
    topic.reload.closed_by_id.should eq(admin.id)
    client.post("/htmx/comments/#{comment.id}?backdoor_user_id=#{author.id}", content: "Edited comment").status_code.should eq(200)
    client.patch("/htmx/reaction?backdoor_user_id=#{author.id}", comment_id: comment.id, reaction_type: "👍").status_code.should eq(200)
    client.post("/htmx/comments/#{comment.id}/withdraw?backdoor_user_id=#{author.id}").status_code.should eq(200)
    client.post("/htmx/comments/#{comment.id}/restore?backdoor_user_id=#{author.id}").status_code.should eq(200)
    client.delete("/htmx/comments/#{comment.id}?backdoor_user_id=#{author.id}").status_code.should eq(200)
    topic.reload.closed?.should be_true
  end

  it "does not restrict document roots or replies" do
    author = UserFactory.create
    topic = create_topic_for_status_changes(author)
    doc = SaveDoc.create!(path_index: "/docs/status-document", content: "Document")
    thread = doc.comment_section!.not_nil!

    SetTopicStatus.run!(topic_id: topic.id, actor: author, status: :closed)

    root = CreateRootComment.run!(comment_section: thread, user_id: author.id, content: "Document root")
    reply = CreateCommentReply.run!(parent: root, user_id: author.id, content: "Document reply")
    client = ApiClient.new

    reply.parent_id.should eq(root.id)
    client.get("/htmx/comments/new?id=#{reply.id}&backdoor_user_id=#{author.id}").status_code.should eq(200)
    client.post("/htmx/comments?backdoor_user_id=#{author.id}", comment_section_id: thread.id, content: "Another root").status_code.should eq(200)
    client.post("/htmx/comments/#{reply.id}/replies?backdoor_user_id=#{author.id}", content: "Nested reply").status_code.should eq(200)
    thread.reload.root_comments_count.should eq(2)
    root.reload.descendants_count.should eq(2)
  end
end
