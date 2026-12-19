require "../spec_helper"

private def notification_topic(author : User) : Topic
  node = SaveNode.create!(name: "通知测试", slug: "notifications", summary: "测试", color: "#16a34a", position: 0)
  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "通知测试主题", content: "正文")
end

describe "Management notifications" do
  around_each do |example|
    admin_email = User.super_admin_email
    User.super_admin_email = "notification-admin@example.com"

    example.run
  ensure
    if admin_email
      User.super_admin_email = admin_email
    end
  end

  it "allows a later mention after a reply, but deduplicates repeated mentions" do
    author = UserFactory.create
    responder = UserFactory.create
    thread = CommentSectionQuery.new.topic_id(notification_topic(author).id).first
    comment = CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "普通回复")
    reply_notification = NotificationQuery.new.user_id(author.id).first
    SaveNotification.update!(reply_notification, read_at: Time.utc)

    comment = UpdateComment.update!(comment, content: "@#{author.login_name} 补充说明", actor_id: responder.id)
    UpdateComment.update!(comment, content: "#{comment.content} 再次编辑", actor_id: responder.id)

    notifications = NotificationQuery.new.user_id(author.id).id.asc_order.results
    notifications.map(&.kind).should eq([Notification::Kind::TopicReply, Notification::Kind::Mention])
    notifications.last.actor_id.should eq(responder.id)
    NotificationQuery.find(reply_notification.id).read_at.should_not be_nil
  end

  it "loads the comment section and topic once for new topic comments, their notifications and the sender's read position" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    parent = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Parent")
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true

    {:root, :reply}.each do |kind|
      Avram::Events::QueryEvent.clear_logged_events

      comment = if kind == :root
                  CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "New root")
                else
                  ReplyToComment.create!(user_id: responder.id, parent_id: parent.id, content: "New reply")
                end

      queries = Avram::Events::QueryEvent.logged_events.map(&.query)

      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM topics") }.should eq(1)
      queries.none? { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM docs") }.should be_true
      comment.comment_section.topic_preloaded?.should be_true
      comment.comment_section.topic.not_nil!.id.should eq(topic.id)
      notification = NotificationQuery.new.for_target(comment).user_id(author.id).first

      notification.kind.should eq(kind == :root ? Notification::Kind::TopicReply : Notification::Kind::CommentReply)
      notification.actor_id.should eq(responder.id)
      notification.source_title.should eq(topic.title)
      TopicReadQuery.new.topic_id(topic.id).user_id(responder.id).first.last_read_reply_id.should eq(comment.id)
    end
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "loads the comment section and document once for new document comments without writing topic read positions" do
    author = UserFactory.create
    responder = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/comment-section-loading", content: "Document")
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    parent = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Parent")
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true

    {:root, :reply}.each do |kind|
      Avram::Events::QueryEvent.clear_logged_events

      comment = if kind == :root
                  CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "@#{author.login_name} New root")
                else
                  ReplyToComment.create!(user_id: responder.id, parent_id: parent.id, content: "New reply")
                end

      queries = Avram::Events::QueryEvent.logged_events.map(&.query)

      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM docs") }.should eq(1)
      queries.none? { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM topics") }.should be_true
      comment.comment_section.doc_preloaded?.should be_true
      comment.comment_section.doc.not_nil!.id.should eq(doc.id)
      notification = NotificationQuery.new.for_target(comment).user_id(author.id).first

      notification.kind.should eq(kind == :root ? Notification::Kind::Mention : Notification::Kind::CommentReply)
      notification.actor_id.should eq(responder.id)
      notification.source_title.should eq(doc.path_index)
      TopicReadQuery.new.user_id(responder.id).any?.should be_false
    end
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "shares one prepared comment across new references, notifications and the sender's read position" do
    author = UserFactory.create
    responder = UserFactory.create
    referenced_author = UserFactory.create
    topic = notification_topic(author)
    referenced = CreateTopic.create!(user_id: referenced_author.id, node_id: topic.node_id, title: "Referenced topic", content: "Body")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    parent = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Parent")
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true

    {:root, :reply}.each do |kind|
      Avram::Events::QueryEvent.clear_logged_events
      content = "@#{author.login_name} See ##{referenced.id}"
      comment = if kind == :root
                  CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: content)
                else
                  ReplyToComment.create!(user_id: responder.id, parent_id: parent.id, content: content)
                end

      queries = Avram::Events::QueryEvent.logged_events.map(&.query)

      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
      comment.comment_section_preloaded?.should be_true
      TopicReferenceQuery.new.source_comment_id(comment.id).topic_id(referenced.id).any?.should be_true
      notifications = NotificationQuery.new.for_target(comment)

      notifications.select_count.should eq(2)
      notifications.user_id(author.id).first.kind.should eq(Notification::Kind::Mention)
      notifications.user_id(referenced_author.id).first.kind.should eq(Notification::Kind::TopicReferenced)
      TopicReadQuery.new.topic_id(topic.id).user_id(responder.id).first.last_read_reply_id.should eq(comment.id)
    end
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "reuses the section loaded by reference synchronization for mentions and admin edit notifications" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    mentioned = UserFactory.create
    topic = notification_topic(author)
    doc = SaveDoc.create!(path_index: "/docs/edit-comment-section-loading", content: "Document")
    topic_thread = CommentSectionQuery.new.topic_id(topic.id).first
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true

    {topic_thread, doc_thread}.each do |thread|
      comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Original")
      Avram::Events::QueryEvent.clear_logged_events

      updated = UpdateComment.update!(comment, content: "@#{mentioned.login_name} Admin edit", actor_id: admin.id)
      queries = Avram::Events::QueryEvent.logged_events.map(&.query)

      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM docs") }.should eq(thread.doc_id ? 1 : 0)
      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM topics") }.should eq(thread.topic_id ? 1 : 0)
      updated.comment_section_preloaded?.should be_true
      notifications = NotificationQuery.new.for_target(updated).id.asc_order.results

      notifications.map(&.kind).should eq([Notification::Kind::Mention, Notification::Kind::CommentEdited])
      notifications.map(&.user_id).should eq([mentioned.id, author.id])
      notifications.map(&.actor_id).should eq([admin.id, admin.id])
      notifications.map(&.source_title).uniq.should eq([thread.topic_id ? topic.title : doc.path_index])
      Avram::Events::QueryEvent.clear_logged_events

      updated = UpdateComment.update!(updated, content: "Author edit without mentions", actor_id: author.id)
      queries = Avram::Events::QueryEvent.logged_events.map(&.query)

      queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
      updated.comment_section_preloaded?.should be_true
      NotificationQuery.new.for_target(updated).select_count.should eq(2)
    end
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "keeps the document preloaded for cascade deletion notifications and restoration" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    doc = SaveDoc.create!(path_index: "/docs/delete-document-loading", content: "Document")
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Root")
    child = ReplyToComment.create!(user_id: admin.id, parent_id: root.id, content: "Child")
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    Avram::Events::QueryEvent.clear_logged_events

    deleted = DeleteComment.delete!(root, actor_id: admin.id, delete_descendants: true)
    queries = Avram::Events::QueryEvent.logged_events.map(&.query)

    queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should eq(1)
    queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM docs") }.should eq(1)
    deleted.comment_section.doc_preloaded?.should be_true
    deleted.comment_section.doc.not_nil!.id.should eq(doc.id)
    CommentQuery.new.only_soft_deleted.id(child.id).first.soft_deleted_at.should eq(deleted.soft_deleted_at)
    notification = NotificationQuery.new.for_target(deleted).kind(Notification::Kind::CommentDeleted).first

    notification.user_id.should eq(author.id)
    notification.actor_id.should eq(admin.id)
    notification.source_title.should eq(doc.path_index)
    restored = RestoreComment.run!(deleted_comment: deleted).not_nil![:comment]

    restored.comment_section.doc_preloaded?.should be_true
    Avram::Events::QueryEvent.clear_logged_events

    restored.comment_section.doc.not_nil!.id.should eq(doc.id)
    Avram::Events::QueryEvent.logged_events.should be_empty
    NotificationQuery.new.for_target(restored).kind(Notification::Kind::CommentDeleted).select_count.should eq(1)
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "does not load the section or send notifications for reactions, withdrawal or an unchanged edit" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Original")
    reading = TopicReadQuery.new.topic_id(topic.id).user_id(author.id).first
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    Avram::Events::QueryEvent.clear_logged_events

    SaveReaction.create!(user_id: author.id, comment_id: comment.id, reaction_type: "👍")
    reaction_counts = comment.reaction_counts
    reaction_counts.👍 += 1
    comment = UpdateCommentReactionCounts.update!(comment, reaction_counts: reaction_counts)
    comment = Comment::SaveOperation.update!(comment, withdrawn: true)
    comment = Comment::SaveOperation.update!(comment, withdrawn: false)
    comment = UpdateComment.update!(comment, content: comment.content, actor_id: admin.id)
    queries = Avram::Events::QueryEvent.logged_events.map(&.query)

    queries.none? { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM comment_sections") }.should be_true
    queries.none? { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM topics") }.should be_true
    NotificationQuery.new.any?.should be_false
    comment.reaction_counts.👍.should eq(1)
    comment.withdrawn?.should be_false
    reading.reload.last_read_reply_id.should eq(reading.last_read_reply_id)
    reading.reload.last_read_at.should eq(reading.last_read_at)
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end

  it "notifies topic owners of actual edits and moves, including repeated operations" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    topic = notification_topic(author)
    node = SaveNode.create!(name: "新节点", slug: "new-node", summary: "测试", color: "#16a34a", position: 0)
    original_node_id = topic.node_id

    topic = UpdateTopic.update!(topic, title: "管理员修改的标题", content: "管理员修改的正文", actor_id: admin.id)
    topic = UpdateTopic.update!(topic, content: "管理员再次修改的正文", actor_id: admin.id)
    topic = UpdateTopic.update!(topic, node_id: node.id, actor_id: admin.id)
    topic = UpdateTopic.update!(topic, node_id: original_node_id, actor_id: admin.id)
    UpdateTopic.update!(topic, title: topic.title, content: topic.content, node_id: topic.node_id, actor_id: admin.id)

    notifications = NotificationQuery.new.user_id(author.id).id.asc_order.results
    notifications.map(&.kind).should eq([
      Notification::Kind::TopicEdited,
      Notification::Kind::TopicEdited,
      Notification::Kind::TopicMoved,
      Notification::Kind::TopicMoved,
    ])
    notifications.map(&.actor_id).uniq!.should eq([admin.id])
    notifications.first.source_title.should eq("管理员修改的标题")
    notifications.first.excerpt.should eq("管理员修改的正文")
    notifications[2].excerpt.should eq("新节点：新节点")
    NotificationQuery.new.user_id(admin.id).any?.should be_false

    UpdateTopic.update!(topic, content: "作者自己编辑", node_id: node.id, actor_id: author.id)
    NotificationQuery.new.select_count.should eq(4)
  end

  it "notifies the author of a title-only admin edit without sending follower notifications" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    follower = UserFactory.create
    topic = notification_topic(author)

    SaveUserFollow.create!(followed_user_id: author.id, follower_id: follower.id)
    SaveTopicFollow.create!(topic_id: topic.id, follower_id: follower.id)

    updated = UpdateTopic.update!(topic, title: "仅修改标题", actor_id: admin.id)
    notifications = NotificationQuery.new.user_id(author.id).results

    updated.content.should eq(topic.content)
    notifications.size.should eq(1)
    notifications.first.kind.should eq(Notification::Kind::TopicEdited)
    notifications.first.actor_id.should eq(admin.id)
    notifications.first.source_title.should eq(updated.title)
    NotificationQuery.new.user_id(follower.id).any?.should be_false

    UpdateTopic.update!(updated, title: updated.title, actor_id: admin.id)

    NotificationQuery.new.select_count.should eq(1)
  end

  it "uses the editor as actor for document comment edits and mentions" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    mentioned = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/management-notifications", content: "文档正文")
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "原评论")

    comment = UpdateComment.update!(comment, content: "@#{mentioned.login_name} 管理员补充", actor_id: admin.id)
    comment = UpdateComment.update!(comment, content: "再次补充", actor_id: admin.id)
    UpdateComment.update!(comment, content: comment.content, actor_id: admin.id)

    notifications = NotificationQuery.new.user_id(author.id).results
    notifications.map(&.kind).should eq([Notification::Kind::CommentEdited, Notification::Kind::CommentEdited])
    notifications.map(&.actor_id).uniq!.should eq([admin.id])
    mention = NotificationQuery.new.user_id(mentioned.id).first
    mention.kind.should eq(Notification::Kind::Mention)
    mention.actor_id.should eq(admin.id)
    mention.url.should eq("/comments/#{comment.id}")
  end

  it "notifies deletions again after restoration without notifying self-deletions" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "被删除的评论")

    DeleteComment.delete!(comment, actor_id: admin.id)
    comment = CommentQuery.new.only_soft_deleted.id(comment.id).first.restore
    NotificationQuery.new.select_count.should eq(1)
    DeleteComment.delete!(comment, actor_id: admin.id)
    DeleteTopic.delete!(topic, actor_id: admin.id)
    topic = TopicQuery.new.only_soft_deleted.id(topic.id).first.restore
    NotificationQuery.new.select_count.should eq(3)
    DeleteTopic.delete!(topic, actor_id: admin.id)

    notifications = NotificationQuery.new.user_id(author.id).id.asc_order.results
    notifications.map(&.kind).should eq([
      Notification::Kind::CommentDeleted,
      Notification::Kind::CommentDeleted,
      Notification::Kind::TopicDeleted,
      Notification::Kind::TopicDeleted,
    ])
    notifications.map(&.actor_id).uniq!.should eq([admin.id])
    notifications.first.excerpt.should eq("被删除的评论")

    topic = TopicQuery.new.only_soft_deleted.id(topic.id).first.restore
    comment = CommentQuery.new.only_soft_deleted.id(comment.id).first.restore
    DeleteComment.delete!(comment, actor_id: author.id)
    DeleteTopic.delete!(topic, actor_id: author.id)
    NotificationQuery.new.select_count.should eq(4)
  end

  it "takes the operator from the session and rejects unauthorized changes" do
    author = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    outsider = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "原评论")

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = ApiClient.new.put("/forum/#{topic.id}?backdoor_user_id=#{outsider.id}", topic: {title: "非法修改"}, content: "非法修改")
      response.status_code.should eq(403)
      response = ApiClient.new.post("/htmx/comments/#{comment.id}?backdoor_user_id=#{outsider.id}", content: "非法修改")
      response.status_code.should eq(403)
      NotificationQuery.new.select_count.should eq(0)

      response = ApiClient.new.put("/forum/#{topic.id}?backdoor_user_id=#{admin.id}", topic: {title: "新标题", actor_id: outsider.id}, content: "新正文")
      response.status_code.should eq(200)
      response = ApiClient.new.post("/htmx/comments/#{comment.id}?backdoor_user_id=#{admin.id}", content: "新评论", comment: {actor_id: outsider.id})
      response.status_code.should eq(200)
      ApiClient.new.delete("/htmx/comments/#{comment.id}?backdoor_user_id=#{admin.id}").status_code.should eq(200)
      ApiClient.new.delete("/forum/#{topic.id}?backdoor_user_id=#{admin.id}").status_code.should eq(303)
    end

    notifications = NotificationQuery.new.user_id(author.id).id.asc_order.results
    notifications.map(&.kind).should eq([
      Notification::Kind::TopicEdited,
      Notification::Kind::CommentEdited,
      Notification::Kind::CommentDeleted,
      Notification::Kind::TopicDeleted,
    ])
    notifications.map(&.actor_id).uniq!.should eq([admin.id])
  end

  it "deduplicates repeated deliveries and rolls back notifications with content changes" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "普通回复")
    NotificationQuery.new.delete

    2.times { NotificationDelivery.comment_created(comment, [] of String) }
    NotificationQuery.new.select_count.should eq(1)

    AppDatabase.transaction do
      UpdateTopic.update!(topic, content: "需要回滚的编辑", actor_id: responder.id)
      AppDatabase.rollback
    end

    TopicQuery.find(topic.id).content.should eq(topic.content)
    NotificationQuery.new.select_count.should eq(1)
  end

  it "uses one duplicate query for multiple recipients and none for management notifications" do
    author = UserFactory.create
    replier = UserFactory.create
    admin = UserFactory.create &.email("notification-admin@example.com")
    followers = Array.new(5) { UserFactory.create }
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    followers.each { |follower| SaveTopicFollow.create!(topic_id: topic.id, follower_id: follower.id) }
    comment = CreateComment.create!(user_id: replier.id, comment_section_id: thread.id, content: "新回复")
    first_notification = NotificationQuery.new.user_id(followers.first.id).first
    SaveNotification.update!(first_notification, read_at: Time.utc)
    NotificationQuery.new.user_id(followers.last.id).delete
    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    Avram::Events::QueryEvent.clear_logged_events

    NotificationDelivery.comment_created(comment, [] of String)
    queries = Avram::Events::QueryEvent.logged_events.map(&.query)

    queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM notifications") }.should eq(1)
    NotificationQuery.new.for_target(comment).select_count.should eq(6)
    NotificationQuery.new.user_id(followers.last.id).first.kind.should eq(Notification::Kind::FollowedTopicReply)
    NotificationQuery.find(first_notification.id).read_at.should_not be_nil
    Avram::Events::QueryEvent.clear_logged_events

    2.times do |index|
      comment = UpdateComment.update!(comment, content: "管理员补充 #{index}", actor_id: admin.id)
    end
    queries = Avram::Events::QueryEvent.logged_events.map(&.query)

    queries.count { |sql| sql.starts_with?("SELECT") && sql.includes?("FROM notifications") }.should eq(0)
    NotificationQuery.new.user_id(replier.id).kind(Notification::Kind::CommentEdited).select_count.should eq(2)
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.clear_logged_events
  end
end

describe "Mention notification preferences" do
  it "defaults to enabled and hides opted-out users from autocomplete until re-enabled" do
    user = UserFactory.create
    other = UserFactory.create
    user.mention_notifications_enabled.should be_true
    response = ApiClient.new.get("/users/#{user.id}/edit?backdoor_user_id=#{user.id}")
    response.status_code.should eq(200)
    response.body.should contain("接收 @提及通知")
    response.body.should contain(%(name="user:mention_notifications_enabled"))

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = ApiClient.new.put("/users/#{user.id}?backdoor_user_id=#{user.id}", user: {mention_notifications_enabled: "false"})
      response.status_code.should eq(200)
      UserQuery.find(user.id).mention_notifications_enabled.should be_false
      UserQuery.find(other.id).mention_notifications_enabled.should be_true
      UserAuditQuery.new.user_id(user.id).any?.should be_false

      response = ApiClient.new.get("/htmx/users/autocomplete?q=#{URI.encode_path(user.login_name)}&backdoor_user_id=#{user.id}")
      JSON.parse(response.body).as_a.map(&.["login_name"].as_s).should_not contain(user.login_name)

      response = ApiClient.new.get("/htmx/users/autocomplete?q=#{URI.encode_path(user.login_name)}&backdoor_user_id=#{other.id}")
      JSON.parse(response.body).as_a.map(&.["login_name"].as_s).should_not contain(user.login_name)

      response = ApiClient.new.put("/users/#{user.id}?backdoor_user_id=#{user.id}", user: {mention_notifications_enabled: "true"})
      response.status_code.should eq(200)
      UserQuery.find(user.id).mention_notifications_enabled.should be_true

      response = ApiClient.new.get("/htmx/users/autocomplete?q=#{URI.encode_path(user.login_name)}&backdoor_user_id=#{user.id}")
      JSON.parse(response.body).as_a.map(&.["login_name"].as_s).should contain(user.login_name)
    end
  end

  it "blocks future mentions from authors, editors and oneself while preserving history" do
    author = UserFactory.create
    mentioned = UserFactory.create
    editor = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "@#{mentioned.login_name} 原有提及")
    historical = NotificationQuery.new.user_id(mentioned.id).first

    mentioned = UpdateUser.update!(mentioned, mention_notifications_enabled: false)
    topic = UpdateTopic.update!(topic, content: "@#{mentioned.login_name} 主题提及", actor_id: author.id)
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "@#{mentioned.login_name} 新评论提及")
    UpdateComment.update!(comment, content: "@#{mentioned.login_name} 他人编辑提及", actor_id: editor.id)
    CreateComment.create!(user_id: mentioned.id, comment_section_id: thread.id, content: "@#{mentioned.login_name} 提及自己")
    NotificationQuery.new.user_id(mentioned.id).select_count.should eq(1)
    NotificationQuery.find(historical.id).excerpt.should eq("@#{mentioned.login_name} 原有提及")

    UpdateUser.update!(mentioned, mention_notifications_enabled: true)
    UpdateTopic.update!(topic, content: "@#{mentioned.login_name} 重新接收提及", actor_id: author.id)
    NotificationQuery.new.user_id(mentioned.id).for_target(topic).first.kind.should eq(Notification::Kind::Mention)
  end

  it "does not suppress ordinary replies or management events when mention notifications are disabled" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "根评论")
    UpdateUser.update!(author, mention_notifications_enabled: false)

    top = CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "@#{author.login_name} 普通主题回复")
    child = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "@#{author.login_name} 直接回复")
    NotificationQuery.new.user_id(author.id).for_target(top).first.kind.should eq(Notification::Kind::TopicReply)
    NotificationQuery.new.user_id(author.id).for_target(child).first.kind.should eq(Notification::Kind::CommentReply)

    root = UpdateComment.update!(root, content: "@#{author.login_name} 编辑根评论", actor_id: responder.id)
    DeleteComment.delete!(root, actor_id: responder.id, delete_descendants: true)
    notifications = NotificationQuery.new.user_id(author.id).for_target(root).id.asc_order.results
    notifications.map(&.kind).should eq([Notification::Kind::CommentEdited, Notification::Kind::CommentDeleted])
    NotificationQuery.new.user_id(author.id).kind(Notification::Kind::Mention).any?.should be_false
  end
end

describe "Notifications" do
  it "groups each page by the visitor's local date without changing read state or HTMX targets" do
    user = UserFactory.create
    actor = UserFactory.create
    times = [Time.utc(2026, 10, 17, 15, 30), Time.utc(2026, 10, 17, 16, 30), Time.utc(2026, 10, 18, 6, 30), Time.utc(2026, 10, 18, 7, 30)]
    notifications = times.map do |at|
      SaveNotification.create!(
        user_id: user.id,
        actor_id: actor.id,
        kind: :mention,
        comment_id: 1_i64,
        source_title: "Grouped notification",
        excerpt: "Excerpt",
        created_at: at
      )
    end

    {"Asia/Shanghai" => [3, 1], "America/Los_Angeles" => [1, 3]}.each do |zone, counts|
      {"en" => ["2026-10-18", "2026-10-17"], "zh-CN" => ["2026年10月18日", "2026年10月17日"]}.each do |locale, labels|
        response = ApiClient.new.headers(Cookie: "time_zone=#{URI.encode_path(zone)}").get("/notifications?locale=#{locale}&backdoor_user_id=#{user.id}")
        document = XML.parse_html(response.body)
        headings = document.xpath_nodes("//h3/time")

        response.status_code.should eq(200)
        headings.map(&.content).should eq(labels)
        headings.map { |heading| heading["datetime"] }.should eq(["2026-10-18", "2026-10-17"])
        document.xpath_nodes("//h3/../div").map(&.xpath_nodes("./form").size).should eq(counts)
        document.xpath_nodes("//section").size.should eq(1)
        document.xpath_nodes("//form").map { |form| form["action"] }.should eq(notifications.reverse.map { |notification| "/notifications/#{notification.id}/read" })
      end
    end

    NotificationQuery.new.user_id(user.id).read_at.is_nil.select_count.should eq(4)
  end

  it "distinguishes replies, mentions and management events with decorative icons" do
    user = UserFactory.create
    actor = UserFactory.create
    notifications = Notification::Kind.values.map do |kind|
      SaveNotification.create!(
        user_id: user.id,
        actor_id: actor.id,
        kind: kind,
        comment_id: 1_i64,
        source_title: kind.to_s,
        excerpt: "Excerpt",
        read_at: kind.value.even? ? Time.utc : nil
      )
    end
    response = ApiClient.new.get("/notifications?locale=en&backdoor_user_id=#{user.id}")
    document = XML.parse_html(response.body)
    paths = notifications.to_h do |notification|
      form = document.xpath_node("//form[@action='/notifications/#{notification.id}/read']").not_nil!
      icon = form.xpath_node(".//img[contains(@src, '/svgs/notifications/')]").not_nil!

      icon["alt"].should eq("")
      form.xpath_node(".//span[@aria-label='#{notification.read_at ? "Read" : "Unread"}']").should_not be_nil
      {notification.kind, icon["src"]}
    end

    response.status_code.should eq(200)
    paths.values.uniq!.size.should eq(5)
    paths[Notification::Kind::TopicReply].should eq(paths[Notification::Kind::CommentReply])
    paths[Notification::Kind::TopicReply].should eq(paths[Notification::Kind::FollowedTopicReply])
    paths[Notification::Kind::TopicEdited].should eq(paths[Notification::Kind::CommentEdited])
    paths[Notification::Kind::TopicDeleted].should eq(paths[Notification::Kind::CommentDeleted])
  end

  it "loads and paginates dialog content without reading notifications automatically" do
    user = UserFactory.create
    other = UserFactory.create
    response = ApiClient.new.get("/notifications?backdoor_user_id=#{user.id}")
    XML.parse_html(response.body).xpath_node("//button[@hx-post='/notifications/read_all'][@disabled]").should_not be_nil
    XML.parse_html(response.body).xpath_node("//section/nav").should be_nil

    21.times do |index|
      SaveNotification.create!(user_id: user.id, actor_id: other.id, kind: :mention,
        comment_id: 1_i64, source_title: "弹窗通知#{index}", excerpt: "通知摘要")
    end
    foreign_notification = SaveNotification.create!(user_id: other.id, actor_id: user.id, kind: :mention,
      comment_id: 1_i64, source_title: "其他用户的通知", excerpt: "不应显示")
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    response = ApiClient.new.get("/notifications?backdoor_user_id=#{user.id}")
    response.status_code.should eq(200)
    response.body.should contain("弹窗通知20")
    response.body.should_not contain("弹窗通知0<")
    response.body.should_not contain("其他用户的通知")
    response.body.should_not contain("<!DOCTYPE")
    document = XML.parse_html(response.body)
    document.xpath_node("//header").should be_nil
    document.xpath_node("//button[@script='on click close the closest <dialog/>']").should be_nil
    document.xpath_nodes("//section//form").size.should eq(20)
    controls = document.xpath_node("//hx-partial[@hx-target='#notifications-controls']/div").not_nil!
    controls["id"].should eq("notifications-controls")
    controls.xpath_nodes(".//a").size.should eq(2)
    document.xpath_nodes("//section//a[contains(@class, 'segmented-option')]").should be_empty
    read_all = controls.xpath_node("./button").not_nil!
    read_all["id"].should eq("notifications-read-all")
    controls["hx-target:inherited"].should eq("#notifications-content")
    controls["hx-swap:inherited"].should eq("innerHTML")
    read_all["disabled"]?.should be_nil

    pagination_container = document.xpath_node("//section/div[nav]").not_nil!
    pagination_container["hx-target:inherited"].should eq("closest section")
    pagination_container["hx-swap:inherited"].should eq("outerHTML show:none")
    pagination_container["hx-push-url:inherited"].should eq("false")
    response.body.should contain("第 1 / 2 页")
    response.body.should contain("21 条未读通知")
    XML.parse_html(response.body).xpath_node("//*[@id='notification-status']//span[@aria-hidden='true']").not_nil!.content.should eq("21")
    NotificationQuery.new.user_id(user.id).read_at.is_nil.select_count.should eq(21)

    response = client.get("/notifications?page=2&backdoor_user_id=#{user.id}")
    response.body.should contain("弹窗通知0")
    response.body.should_not contain("弹窗通知20")
    response.body.should contain("第 2 / 2 页")
    response.body.should contain("21 条未读通知")

    oldest_id = NotificationQuery.new.user_id(user.id).id.asc_order.first.id
    NotificationQuery.new.user_id(user.id).id.not.eq(oldest_id).update(read_at: Time.utc)
    response = client.get("/notifications?backdoor_user_id=#{user.id}")
    XML.parse_html(response.body).xpath_node("//button[@hx-post='/notifications/read_all'][@disabled]").should be_nil

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = client.post("/notifications/read_all?backdoor_user_id=#{user.id}")
      response.status_code.should eq(200)
      response.headers["Location"]?.should be_nil
      response.body.should contain("弹窗通知20")
      response.body.should contain("第 1 / 2 页")
      XML.parse_html(response.body).xpath_node("//a[@href='/notifications?only_show_unread=false&page=2']").should_not be_nil
      response.body.should contain(%(hx-target="#notification-status"))
      response.body.should_not contain("条未读通知")
      XML.parse_html(response.body).xpath_node("//hx-partial[@hx-target='#notifications-controls']/div/button[@disabled]").should_not be_nil
      NotificationQuery.new.user_id(user.id).read_at.is_nil.any?.should be_false
      NotificationQuery.find(foreign_notification.id).read_at.should be_nil
    end

    response = client.get("/notifications?backdoor_user_id=#{user.id}")
    response.body.should contain(%(hx-target="#notification-status"))
    response.body.should_not contain("条未读通知")
    client.get("/notifications").status_code.should eq(401)
  end

  it "refreshes the current user's bell through heartbeats without marking notifications read" do
    user = UserFactory.create
    other = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/notification-status", content: "文档正文")
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    client = ApiClient.new.headers("HX-Current-URL": "http://localhost/notifications", "HX-Request-Type": "partial")
    path = "/htmx/online_users?backdoor_user_id=#{user.id}"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = client.patch(path)
      response.status_code.should eq(200)
      response.body.should contain("在线用户")
      response.body.should contain(%(hx-target="#notification-status"))
      response.body.should_not contain("条未读通知")
      response.body.should contain(%(aria-controls="notifications-dialog"))

      response = client.post("/htmx/comments?backdoor_user_id=#{user.id}", comment_section_id: thread.id, content: "@#{user.login_name} 提交后更新通知")
      response.status_code.should eq(200)
      response.body.should_not contain(%(hx-target="#notification-status"))
      NotificationQuery.new.user_id(user.id).read_at.is_nil.select_count.should eq(1)

      response = client.patch(path)
      response.body.should contain("1 条未读通知")
      XML.parse_html(response.body).xpath_node("//*[@id='notification-status']//span[@aria-hidden='true']").not_nil!.content.should eq("1")
      client.patch("/htmx/online_users?backdoor_user_id=#{other.id}").body.should_not contain("条未读通知")

      NotificationQuery.new.user_id(user.id).update(read_at: Time.utc)
      response = client.patch(path)
      response.body.should_not contain("条未读通知")
      XML.parse_html(response.body).xpath_node("//*[@id='notification-status']//span[@aria-hidden='true']").should be_nil

      response = client.patch("/htmx/online_users")
      response.status_code.should eq(200)
      response.body.should contain("在线用户")
      response.body.should_not contain("<hx-partial")
    end

    response = client.headers("HX-Request-Type": "full").get("/forum?backdoor_user_id=#{user.id}")
    response.body.should contain(%(id="notifications-dialog"))
    document = XML.parse_html(response.body)
    header = document.xpath_node("//dialog[@id='notifications-dialog']//header").not_nil!
    header.xpath_node(".//button[@script='on click close the closest <dialog/>']").should_not be_nil
    header.xpath_node(".//button[@id='notifications-read-all'][@disabled]").should_not be_nil
    header.xpath_node("./div[@id='notifications-controls']//a[@href='/notifications?only_show_unread=true']").should_not be_nil
    document.xpath_node("//dialog[@id='notifications-dialog']/div[@id='notifications-content'][contains(@class, 'overflow-y-auto')]").should_not be_nil
    response.body.should_not contain("nav-icon-link is-active")
  end

  it "caps the bell badge at 99+ while keeping the exact unread count accessible" do
    user = UserFactory.create
    actor = UserFactory.create
    100.times do
      SaveNotification.create!(user_id: user.id, actor_id: actor.id, kind: :mention,
        comment_id: 1_i64, source_title: "通知", excerpt: "摘要")
    end

    response = ApiClient.new.get("/notifications?backdoor_user_id=#{user.id}")
    response.body.should contain("100 条未读通知")
    XML.parse_html(response.body).xpath_node("//*[@id='notification-status']//span[@aria-hidden='true']").not_nil!.content.should eq("99+")
  end

  it "deduplicates topic and direct-reply recipients and excludes implicit self-notifications" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "自己的主题")
    NotificationQuery.new.select_count.should eq(0)

    child = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "回复作者")
    notifications = NotificationQuery.new.for_target(child).results
    notifications.size.should eq(1)
    notifications.first.user_id.should eq(author.id)
    notifications.first.kind.should eq(Notification::Kind::CommentReply)

    grandchild = ReplyToComment.create!(user_id: author.id, parent_id: child.id, content: "再次回复")
    NotificationQuery.new.for_target(grandchild).first.user_id.should eq(responder.id)

    mentioned_reply = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "@#{author.login_name} 明确提及")
    NotificationQuery.new.for_target(mentioned_reply).select_count.should eq(1)
    NotificationQuery.new.for_target(mentioned_reply).first.kind.should eq(Notification::Kind::Mention)
  end

  it "allows explicit self-mentions but does not notify ordinary self-replies" do
    author = UserFactory.create &.login_name("xiaoming")
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "自己的主题")
    ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "回复自己")
    NotificationQuery.new.select_count.should eq(0)

    child = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "@xiaoming 明确提及自己")
    notification = NotificationQuery.new.for_target(child).first
    notification.user_id.should eq(author.id)
    notification.kind.should eq(Notification::Kind::Mention)

    UpdateComment.update!(root, content: "@xiaoming 编辑时提及自己", actor_id: root.user_id)
    NotificationQuery.new.for_target(root).first.user_id.should eq(author.id)
    UpdateTopic.update!(topic, content: "@xiaoming 主题里提及自己", actor_id: topic.user_id)
    NotificationQuery.new.for_target(topic).first.user_id.should eq(author.id)
    new_topic = CreateTopic.create!(user_id: author.id, node_id: topic.node_id, title: "自我提及", content: "@xiaoming")
    NotificationQuery.new.for_target(new_topic).first.user_id.should eq(author.id)
  end

  it "notifies the topic author and a different parent author, and supports document replies" do
    author = UserFactory.create
    parent_author = UserFactory.create
    responder = UserFactory.create
    thread = CommentSectionQuery.new.topic_id(notification_topic(author).id).first
    root = CreateComment.create!(user_id: parent_author.id, comment_section_id: thread.id, content: "根评论")
    child = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "子评论")
    NotificationQuery.new.for_target(child).results.map(&.user_id).sort!.should eq([author.id, parent_author.id].sort)

    doc = SaveDoc.create!(path_index: "/docs/notifications", content: "文档正文")
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    doc_root = CreateComment.create!(user_id: parent_author.id, comment_section_id: doc_thread.id, content: "文档评论")
    NotificationQuery.new.for_target(doc_root).any?.should be_false
    doc_child = ReplyToComment.create!(user_id: responder.id, parent_id: doc_root.id, content: "文档子评论")
    notification = NotificationQuery.new.for_target(doc_child).first
    notification.user_id.should eq(parent_author.id)
    notification.source_title.should eq("/docs/notifications")
    notification.excerpt.should eq("文档子评论")

    DocQuery.new.id(doc.id).update(content: nil)
    response = ApiClient.new.get(notification.url)
    response.status_code.should eq(404)
    response.body.should contain("评论已删除或暂不可见")
  end

  it "ignores code and email mentions, and notifies new mentions only once after editing" do
    author = UserFactory.create
    mentioned = UserFactory.create &.login_name("xiaoming")
    added = UserFactory.create &.login_name("new_friend")
    code_user = UserFactory.create &.login_name("example_user")
    thread = CommentSectionQuery.new.topic_id(notification_topic(author).id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: <<-MARKDOWN)
      请@xiaoming，看看这个例子。`@example_user` 并不是提及。

      ```crystal
      @example_user
      ```

      email@example_user
      MARKDOWN

    NotificationQuery.new.for_target(comment).results.map(&.user_id).should eq([mentioned.id])
    NotificationQuery.new.user_id(code_user.id).any?.should be_false
    NotificationQuery.new.user_id(mentioned.id).update(read_at: Time.utc)

    comment = UpdateComment.update!(comment, content: "@xiaoming @new_friend @new_friend", actor_id: comment.user_id)
    UpdateComment.update!(comment, content: "@xiaoming @new_friend 再次编辑", actor_id: comment.user_id)
    NotificationQuery.new.for_target(comment).select_count.should eq(2)
    NotificationQuery.new.user_id(mentioned.id).first.read_at.should_not be_nil
    NotificationQuery.new.user_id(added.id).first.kind.should eq(Notification::Kind::Mention)
  end

  it "supports mentions in topics and limits mention recipients" do
    author = UserFactory.create
    users = Array.new(7) { |index| UserFactory.create &.nickname("被提及#{index}") }
    topic = notification_topic(author)
    topic = UpdateTopic.update!(topic, content: users.map { |user| "@#{user.login_name}" }.join(" "), actor_id: topic.user_id)
    NotificationQuery.new.for_target(topic).select_count.should eq(5)
    UpdateTopic.update!(topic, content: "#{topic.content} 再次编辑", actor_id: topic.user_id)
    NotificationQuery.new.for_target(topic).select_count.should eq(5)

    new_topic = CreateTopic.create!(user_id: author.id, node_id: topic.node_id, title: "提及", content: "@#{users.last.login_name}")
    notification = NotificationQuery.new.for_target(new_topic).first
    notification.user_id.should eq(users.last.id)
    notification.actor_id.should eq(author.id)
    notification.source_title.should eq(new_topic.title)
    notification.excerpt.should eq(new_topic.content)
  end

  it "uses linked handles in content order for the five-recipient limit" do
    author = UserFactory.create
    users = Array.new(7) { UserFactory.create }.reverse
    topic = notification_topic(author)
    content = users.map { |user| "@#{user.login_name}" }.join(" ")

    UpdateTopic.update!(topic, content: content, actor_id: topic.user_id)

    recipients = NotificationQuery.new.for_target(topic).results.map(&.user_id)
    recipients.to_set.should eq(users.first(5).map(&.id).to_set)

    response = ApiClient.new.get("/forum/new?backdoor_user_id=#{author.id}")
    response.status_code.should eq(200)
    XML.parse_html(response.body).xpath_node("//textarea[@name='content']").not_nil!["placeholder"].should contain("最多提及 5 人，超出部分不发送通知。")
  end

  it "uses rendered links for notifications, skipping callouts, existing links and code" do
    author = UserFactory.create
    mentioned = UserFactory.create &.login_name("_zw_963")
    ignored = UserFactory.create &.login_name("ignored_user")
    topic = notification_topic(author)
    content = <<-MARKDOWN
    [@#{ignored.login_name}](https://example.com)
    `@#{ignored.login_name}`
    <a href="https://example.com">@#{ignored.login_name}</a>
    <code>@#{ignored.login_name}</code>
    text <iframe>@#{ignored.login_name}</iframe>

    ```info
    谢谢 @#{ignored.login_name}中文。
    ```

    正文里提及 @#{mentioned.login_name}中文。
    MARKDOWN
    topic = UpdateTopic.update!(topic, content: content, actor_id: topic.user_id)

    notifications = NotificationQuery.new.for_target(topic).results
    notifications.map(&.user_id).should eq([mentioned.id])
    notifications.first.kind.should eq(Notification::Kind::Mention)
    topic.content_html.not_nil!.should contain(%(href="/users/#{mentioned.login_name}/profile"))
    topic.content_html.not_nil!.should_not contain(%(href="/users/#{ignored.login_name}/profile"))
  end

  it "does not notify users mentioned only in reference links" do
    author = UserFactory.create
    mentioned = UserFactory.create &.login_name("_ref_user")
    topic = notification_topic(author)
    topic = UpdateTopic.update!(
      topic,
      content: "[@#{mentioned.login_name}]\n\n[@#{mentioned.login_name.upcase}]: https://example.com/profile",
      actor_id: author.id
    )

    topic.content_html.not_nil!.should contain(%(href="https://example.com/profile"))
    topic.content_html.not_nil!.should_not contain("/users/")
    NotificationQuery.new.user_id(mentioned.id).any?.should be_false
  end

  it "matches full usernames while treating trailing separators as punctuation" do
    plain = UserFactory.create &.login_name("some.user")
    compound = UserFactory.create &.login_name("SomeUser_he-him")
    UserQuery.new.with_login_names(UserMarkdown.render("@SomeUser_he-him @some.user.")[:mentions]).id.asc_order.results.map(&.id).should eq([plain.id, compound.id])
    UserQuery.new.with_login_names(UserMarkdown.render("@some.user")[:mentions]).id.asc_order.results.map(&.id).should eq([plain.id])
    UserQuery.new.with_login_names(UserMarkdown.render("@some.user.. @some.user_ @some.user-")[:mentions]).id.asc_order.results.map(&.id).should eq([plain.id])
    UserQuery.new.with_login_names(UserMarkdown.render("@some.user..other @some__user @some.user@other")[:mentions]).results.should be_empty
  end

  it "preserves leading underscores and recognizes mentions next to Markdown formatting" do
    ["_zw_963", "a_b_c", "zw_96_3", "some.user", "Name-23"].each do |login_name|
      user = UserFactory.create &.login_name(login_name)

      ["@#{login_name}", "谢谢 @#{login_name}.", "(@#{login_name})", "@#{login_name} hello_", "**@#{login_name}**", "_@#{login_name}_", "请@#{login_name}，看看。", "@#{login_name}中文", "hello_@#{login_name}"].each do |content|
        UserQuery.new.with_login_names(UserMarkdown.render(content)[:mentions]).id.asc_order.results.map(&.id).should eq([user.id])
      end
    end
  end

  it "only notifies for unescaped mentions when saving topics and comments" do
    author = UserFactory.create
    mentioned = UserFactory.create &.login_name("zw963")
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first

    (1..4).each do |count|
      source = "谢谢 #{"\\" * count}@#{mentioned.login_name}。"
      comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: source)
      new_topic = CreateTopic.create!(user_id: author.id, node_id: topic.node_id, title: "转义提及测试", content: source)

      NotificationQuery.new.user_id(mentioned.id).for_target(comment).kind(Notification::Kind::Mention).any?.should eq(count.even?)
      NotificationQuery.new.user_id(mentioned.id).for_target(new_topic).kind(Notification::Kind::Mention).any?.should eq(count.even?)

      comment.content.should eq(source)
      new_topic.content.should eq(source)
    end
  end

  it "does not notify for mentions inside code, links, image labels or HTML attributes" do
    user = UserFactory.create &.login_name("_zw_963")

    ["`@#{user.login_name}`", "```\n@#{user.login_name}\n```", "[@#{user.login_name}](https://example.com)", "[link](https://example.com/@#{user.login_name})", "![@#{user.login_name}](https://example.com/image.png)", %(<span title="@#{user.login_name}">text</span>), "mail@#{user.login_name}"].each do |content|
      UserQuery.new.with_login_names(UserMarkdown.render(content)[:mentions]).results.should be_empty
    end
  end

  it "keeps historical snapshots but blocks navigation to hidden content" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "私有根评论")
    child = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "隐藏正文不能泄露")
    DeleteComment.delete!(root, delete_descendants: true)

    notification = NotificationQuery.new.for_target(child).first
    response = ApiClient.new.get("/notifications?backdoor_user_id=#{author.id}")
    response.status_code.should eq(200)
    response.body.should contain(topic.title)
    response.body.should contain(child.content)
    response.body.should contain(%(hx-boost="false"))
    response = ApiClient.new.get(notification.url)
    response.status_code.should eq(404)
    response.body.should contain("评论已删除或暂不可见")
    response.body.should_not contain(child.content)

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      response = ApiClient.new.post("/notifications/#{notification.id}/read?backdoor_user_id=#{author.id}")
      response.status_code.should eq(303)
      response.headers["Location"].should contain(notification.url)
      NotificationQuery.find(notification.id).read_at.should_not be_nil
    end

    CommentQuery.new.only_soft_deleted.id(root.id).first.restore
    ApiClient.new.get(notification.url).status_code.should eq(404)
    CommentQuery.new.only_soft_deleted.id(child.id).first.restore

    ApiClient.new.get(notification.url).status_code.should eq(303)
    DeleteTopic.delete!(topic)
    ApiClient.new.get(notification.url).status_code.should eq(404)
    response = ApiClient.new.get("/forum/#{topic.id}")
    response.status_code.should eq(404)
    response.body.should contain("主题已删除或暂不可见")
  end

  it "retains notification snapshots after the target is physically deleted" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    comment = CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "历史通知摘要")
    notification = NotificationQuery.new.for_target(comment).first

    CommentQuery.new.id(comment.id).delete

    NotificationQuery.find(notification.id).excerpt.should eq(comment.content)
    response = ApiClient.new.get(notification.url)
    response.status_code.should eq(404)
    response.body.should contain("评论已删除或暂不可见")

    topic = UpdateTopic.update!(topic, content: "@#{responder.login_name}", actor_id: topic.user_id)
    notification = NotificationQuery.new.for_target(topic).first

    TopicQuery.new.id(topic.id).delete

    NotificationQuery.find(notification.id).source_title.should eq(topic.title)
    response = ApiClient.new.get(notification.url)
    response.status_code.should eq(404)
    response.body.should contain("主题已删除或暂不可见")
  end

  it "captures escaped, character-limited snapshots and does not rewrite them after edits" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = notification_topic(author)
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    content = %(<script>alert("snapshot")</script>) + "中文摘要" * 40
    comment = CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: content)
    notification = NotificationQuery.new.for_target(comment).first

    notification.actor_id.should eq(responder.id)
    notification.source_title.should eq(topic.title)
    notification.excerpt.should eq(content[0, 120])
    notification.excerpt.size.should eq(120)

    UpdateUser.update!(responder, nickname: "新名字")
    UpdateTopic.update!(topic, title: "新主题标题", content: "编辑后的主题正文", actor_id: topic.user_id)
    UpdateComment.update!(comment, content: "编辑后的评论正文", actor_id: comment.user_id)
    notification = NotificationQuery.find(notification.id)
    notification.actor_id.should eq(responder.id)
    notification.source_title.should eq(topic.title)
    notification.excerpt.should eq(content[0, 120])

    response = ApiClient.new.get("/notifications?backdoor_user_id=#{author.id}")
    response.status_code.should eq(200)
    response.body.should contain("新名字")
    response.body.should contain("&lt;script&gt;")
    response.body.should_not contain(%(<script>alert("snapshot")</script>))
    response.body.should_not contain("编辑后的评论正文")

    DeleteComment.delete!(comment)
    ApiClient.new.get(notification.url).status_code.should eq(404)
    notification = SaveNotification.update!(notification, read_at: Time.utc)
    notification.excerpt.should eq(content[0, 120])
    notification.read_at.should_not be_nil
  end

  it "scopes read operations to the recipient and does not mark a list read automatically" do
    author = UserFactory.create
    responder = UserFactory.create
    thread = CommentSectionQuery.new.topic_id(notification_topic(author).id).first
    comment = CreateComment.create!(user_id: responder.id, comment_section_id: thread.id, content: "回复")
    notification = NotificationQuery.new.for_target(comment).first
    ApiClient.new.get("/notifications?backdoor_user_id=#{author.id}").status_code.should eq(200)
    NotificationQuery.find(notification.id).read_at.should be_nil

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      ApiClient.new.post("/notifications/#{notification.id}/read?backdoor_user_id=#{responder.id}").status_code.should eq(404)
      NotificationQuery.find(notification.id).read_at.should be_nil
      response = ApiClient.new.post("/notifications/#{notification.id}/read?backdoor_user_id=#{author.id}")
      response.status_code.should eq(303)
      response.headers["Location"].should contain("/comments/#{comment.id}")
      NotificationQuery.find(notification.id).read_at.should_not be_nil

      other = SaveNotification.create!(
        user_id: responder.id,
        actor_id: author.id,
        kind: Notification::Kind::Mention,
        topic_id: notification.topic_id,
        comment_id: notification.comment_id,
        source_title: notification.source_title,
        excerpt: comment.content[0, 120]
      )
      ApiClient.new.post("/notifications/read_all?backdoor_user_id=#{author.id}").status_code.should eq(200)
      NotificationQuery.find(other.id).read_at.should be_nil
    end
  end

  it "locates root and child comments beyond the first page" do
    author = UserFactory.create
    responder = UserFactory.create
    thread = CommentSectionQuery.new.topic_id(notification_topic(author).id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "要定位的根评论")
    child = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "要定位的子评论")
    (App::SMALL_PER_PAGE + 1).times do |index|
      CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "较新根评论#{index}")
      ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "较新子评论#{index}")
    end

    {"comment_section_id=#{thread.id}", "root_id=#{root.id}"}.each do |target|
      {"asc", "desc"}.each do |order|
        response = ApiClient.new.get("/htmx/comments?#{target}&order_by=#{order}")

        response.status_code.should eq(200)
        XML.parse_html(response.body).xpath_nodes("//article[starts-with(@id, 'comment-')]").size.should eq(App::SMALL_PER_PAGE)
      end
    end

    root_response = ApiClient.new.get("/htmx/comments?comment_section_id=#{thread.id}&comment_id=#{child.id}")
    root_response.status_code.should eq(200)
    root_response.body.should contain("要定位的根评论")
    root_response.body.should contain("正在定位评论")
    child_response = ApiClient.new.get("/htmx/comments?root_id=#{root.id}&comment_id=#{child.id}")
    child_response.status_code.should eq(200)
    child_response.body.should contain("要定位的子评论")
    focused_card = XML.parse_html(child_response.body).xpath_node("//article[@id='comment-#{child.id}']").not_nil!
    focused_card["script"].should contain("scroll to the middle of me\n")
    focused_card["script"].should_not contain("smoothly")
    focused_card["script"].should contain("comment-focused")
    [root, child].each do |comment|
      location = ApiClient.new.get("/comments/#{comment.id}").headers["Location"]
      location.should contain("?comment_id=#{comment.id}")
      URI.parse(location).fragment.should be_nil
    end
  end

  it "requires at least two characters for mention autocomplete" do
    user = UserFactory.create &.login_name("zw963")

    ["", "z", " z ", "_"].each do |prefix|
      response = ApiClient.new.get("/htmx/users/autocomplete?q=#{URI.encode_path(prefix)}&backdoor_user_id=#{user.id}")

      response.status_code.should eq(200)
      JSON.parse(response.body).as_a.should be_empty
    end

    response = ApiClient.new.get("/htmx/users/autocomplete?q=zw&backdoor_user_id=#{user.id}")

    response.status_code.should eq(200)
    JSON.parse(response.body).as_a.map(&.["login_name"].as_s).should eq([user.login_name])
  end

  it "requires authentication for autocomplete and treats LIKE wildcards literally" do
    user = UserFactory.create
    UserFactory.create &.login_name("MingMoon")
    UserFactory.create &.login_name("MingSky")
    UserFactory.create &.login_name("Ming_Sky")
    ApiClient.new.headers("HX-Request-Type": "partial").get("/htmx/users/autocomplete?q=#{URI.encode_path("Ming")}").status_code.should eq(401)
    response = ApiClient.new.get("/htmx/users/autocomplete?q=#{URI.encode_path("ming_")}&backdoor_user_id=#{user.id}")
    response.status_code.should eq(200)
    JSON.parse(response.body).as_a.map(&.["login_name"].as_s).should eq(["Ming_Sky"])
  end

  it "searches only login names while displaying nicknames" do
    first = UserFactory.create do |user|
      user.nickname("Billy Zheng")
      user.login_name("zw963")
    end
    second = UserFactory.create do |user|
      user.nickname("Billy Zheng")
      user.login_name("another_billy")
    end

    response = ApiClient.new.get("/htmx/users/autocomplete?q=bILLY&backdoor_user_id=#{first.id}")
    JSON.parse(response.body).as_a.should be_empty

    response = ApiClient.new.get("/htmx/users/autocomplete?q=another&backdoor_user_id=#{first.id}")
    candidates = JSON.parse(response.body).as_a
    candidates.map(&.["login_name"].as_s).should eq([second.login_name])
    candidates.first["nickname"].as_s.should eq("Billy Zheng")

    response = ApiClient.new.get("/htmx/users/autocomplete?q=ZW9&backdoor_user_id=#{first.id}")
    JSON.parse(response.body).as_a.first["login_name"].as_s.should eq(first.login_name)
    UserQuery.new.with_login_names(UserMarkdown.render("@zw963")[:mentions]).id.asc_order.results.map(&.id).should eq([first.id])
    UserQuery.new.with_login_names(UserMarkdown.render("@Billy")[:mentions]).results.should be_empty
  end
end
