require "../spec_helper"

private def mute_topic(author : User, slug : String = "muted") : Topic
  node = SaveNode.create!(name: slug, slug: slug, summary: "Mutes", color: "#0284c7", position: 0)

  CreateTopic.create!(user_id: author.id, node_id: node.id, title: slug, content: "Topic body")
end

describe "Topic mutes" do
  it "classifies notification kinds by admin actions, not the actor's role" do
    admin_kinds = {
      Notification::Kind::TopicEdited,
      Notification::Kind::TopicMoved,
      Notification::Kind::TopicDeleted,
      Notification::Kind::CommentEdited,
      Notification::Kind::CommentDeleted,
    }

    admin_kinds.map(&.value).should eq({100, 101, 102, 103, 104})

    Notification::Kind.values.each do |kind|
      kind.from_admin_action?.should eq(admin_kinds.includes?(kind))
    end
  end

  it "suppresses ordinary replies, direct replies, mentions and followed-user notices inside the muted topic" do
    author = UserFactory.create
    responder = UserFactory.create
    reader = UserFactory.create
    topic = mute_topic(author)
    section = CommentSectionQuery.new.topic_id(topic.id).first
    parent = CreateComment.create!(user_id: reader.id, comment_section_id: section.id, content: "Parent")

    SaveTopicFollow.create!(topic_id: topic.id, follower_id: reader.id)
    SaveUserFollow.create!(followed_user_id: responder.id, follower_id: reader.id)
    [author, reader].each { |user| SaveTopicMute.create!(topic_id: topic.id, user_id: user.id) }

    normal = CreateComment.create!(user_id: responder.id, comment_section_id: section.id, content: "New reply")
    reply = ReplyToComment.create!(user_id: responder.id, parent_id: parent.id, content: "@#{reader.login_name} @#{author.login_name} Direct reply")
    UpdateComment.update!(reply, content: "#{reply.content} Edited", actor_id: responder.id)

    [normal, reply].each do |comment|
      [author, reader].each do |user|
        NotificationQuery.new.for_target(comment).user_id(user.id).any?.should be_false
      end
    end

    TopicFollowQuery.new.topic_id(topic.id).follower_id(reader.id).any?.should be_true
    TopicQuery.new.id(topic.id).any?.should be_true
    TopicReading.unread_ids(user_id: reader.id, topic_ids: [topic.id]).should contain(topic.id)
  end

  it "retains moderation notices and leaves document and other-topic notifications unaffected" do
    author = UserFactory.create
    responder = UserFactory.create
    admin = UserFactory.create &.role(User::Role::Admin)
    topic = mute_topic(author)
    other = mute_topic(author, "not-muted")

    SaveTopicMute.create!(topic_id: topic.id, user_id: author.id)
    NotificationDelivery.edited_by_admin(topic, admin.id)
    NotificationDelivery.topic_moved_by_admin(topic, admin.id)
    NotificationDelivery.deleted_by_admin(topic, admin.id)

    NotificationQuery.new.for_target(topic).user_id(author.id).results.map(&.kind).to_set.should eq(Set{
      Notification::Kind::TopicEdited,
      Notification::Kind::TopicMoved,
      Notification::Kind::TopicDeleted,
    })

    section = CommentSectionQuery.new.topic_id(other.id).first
    other_reply = CreateComment.create!(user_id: responder.id, comment_section_id: section.id, content: "Other topic reply")
    NotificationQuery.new.for_target(other_reply).user_id(author.id).any?.should be_true

    doc = SaveDoc.create!(path_index: "/docs/mutes", content: "Doc")
    doc_section = CommentSectionQuery.new.doc_id(doc.id).first
    doc_comment = CreateComment.create!(user_id: responder.id, comment_section_id: doc_section.id, content: "@#{author.login_name} Document mention")
    NotificationQuery.new.for_target(doc_comment).user_id(author.id).kind(Notification::Kind::Mention).any?.should be_true
  end

  it "suppresses references originating in the muted discussion but not references from elsewhere" do
    author = UserFactory.create
    responder = UserFactory.create
    muted = mute_topic(responder)
    target = mute_topic(author, "reference-target")
    outside = mute_topic(responder, "outside-reference")
    section = CommentSectionQuery.new.topic_id(muted.id).first

    SaveTopicMute.create!(topic_id: muted.id, user_id: author.id)
    comment = CreateComment.create!(user_id: responder.id, comment_section_id: section.id, content: "Reference ##{target.id}")
    NotificationQuery.new.for_target(comment).user_id(author.id).any?.should be_false

    SaveTopicMute.create!(topic_id: target.id, user_id: author.id)
    outside = UpdateTopic.update!(outside, content: "Reference ##{target.id}", actor_id: responder.id)
    NotificationQuery.new.for_target(outside).user_id(author.id).kind(Notification::Kind::TopicReferenced).any?.should be_true
  end

  it "is independent of following and preserves existing notices when muting or unmuting" do
    author = UserFactory.create
    responder = UserFactory.create
    topic = mute_topic(author)
    section = CommentSectionQuery.new.topic_id(topic.id).first
    before = CreateComment.create!(user_id: responder.id, comment_section_id: section.id, content: "Before mute")
    original = NotificationQuery.new.for_target(before).user_id(author.id).first
    read = TopicReadQuery.new.topic_id(topic.id).user_id(author.id).first
    client = ApiClient.new.headers("HX-Request-Type": "partial")

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      2.times do
        response = client.post("/forum/#{topic.id}/mute?backdoor_user_id=#{author.id}", user_id: responder.id)
        response.status_code.should eq(200)
        response.body.should contain("hx-delete=")
        response.headers["Location"]?.should be_nil
      end

      TopicMuteQuery.new.topic_id(topic.id).user_id(author.id).select_count.should eq(1)
      TopicMuteQuery.new.topic_id(topic.id).user_id(responder.id).any?.should be_false
      TopicReadQuery.new.id(read.id).first.last_read_at.should eq(read.last_read_at)
      NotificationQuery.find(original.id).read_at.should be_nil

      during = CreateComment.create!(user_id: responder.id, comment_section_id: section.id, content: "During mute")
      NotificationQuery.new.for_target(during).user_id(author.id).any?.should be_false

      2.times { client.delete("/forum/#{topic.id}/mute?backdoor_user_id=#{author.id}").status_code.should eq(200) }
      after = CreateComment.create!(user_id: responder.id, comment_section_id: section.id, content: "After unmute")
      NotificationQuery.new.for_target(after).user_id(author.id).any?.should be_true
      NotificationQuery.new.for_target(during).user_id(author.id).any?.should be_false
    end

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      client.post("/forum/#{topic.id}/mute").status_code.should eq(401)
      DeleteTopic.delete!(topic)
      client.post("/forum/#{topic.id}/mute?backdoor_user_id=#{author.id}").status_code.should eq(404)
    end
  end
end
