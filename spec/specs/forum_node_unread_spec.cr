require "../spec_helper"
require "timecop"

private def unread_navigation_node(slug : String) : Node
  SaveNode.create!(name: slug, slug: slug, summary: "Unread navigation", color: "#0284c7", position: 0)
end

private def unread_navigation_topic(author : User, node : Node) : Topic
  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Unread navigation topic", content: "Topic body")
end

private def marked_unread_nodes(body : String) : Array(String)
  XML.parse_html(body)
    .xpath_nodes("//aside[nav]/nav//a[span[@title='近七天未读']]/span[1]/text()")
    .map(&.content).sort
end

describe "Unread node indicators" do
  it "uses the same seven-day activity boundary as the unread filter and excludes read, deleted and empty nodes" do
    author = UserFactory.create
    reader = UserFactory.create
    recent_node = unread_navigation_node("recent-unread")
    boundary_node = unread_navigation_node("boundary-unread")
    expired_node = unread_navigation_node("expired-unread")
    read_node = unread_navigation_node("already-read")
    deleted_node = unread_navigation_node("deleted-topic")
    empty_node = unread_navigation_node("empty-node")
    recent = unread_navigation_topic(author, recent_node)
    another_recent = unread_navigation_topic(author, recent_node)
    boundary = unread_navigation_topic(author, boundary_node)
    expired = unread_navigation_topic(author, expired_node)
    read = unread_navigation_topic(author, read_node)
    deleted = unread_navigation_topic(author, deleted_node)
    now = Time.utc(2026, 11, 23, 12)
    cutoff = now - TopicReading::UNREAD_PERIOD

    TopicQuery.new.id.in([recent.id, another_recent.id]).update(created_at: now - 30.days, last_active_at: cutoff + 1.microsecond)
    TopicQuery.new.id(boundary.id).update(last_active_at: cutoff)
    TopicQuery.new.id(expired.id).update(last_active_at: cutoff - 1.microsecond)
    TopicReading.mark_as_read(topic_id: read.id, user_id: reader.id, last_reply_id: nil)
    DeleteTopic.delete!(deleted)

    Timecop.freeze(now) do
      {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
        {false, true}.each do |only_show_unread|
          response = client.get("/forum?only_show_unread=#{only_show_unread}&locale=zh-CN&backdoor_user_id=#{reader.id}")

          response.status_code.should eq(200)
          marked_unread_nodes(response.body).should eq([boundary_node.name, recent_node.name].sort)
        end

        response = client.get("/forum?node=#{expired_node.slug}&only_show_unread=true&locale=zh-CN&backdoor_user_id=#{reader.id}")
        document = XML.parse_html(response.body)

        response.status_code.should eq(200)
        document.xpath_nodes("//section[@id='forum-topics']//h2/a").should be_empty
        marked_unread_nodes(response.body).should_not contain(expired_node.name)
        document.xpath_node("//nav//a[span[contains(., '#{empty_node.name}')]]").should_not be_nil
      end
    end

    Timecop.freeze(now + 1.microsecond) do
      response = ApiClient.new.get("/forum?locale=zh-CN&backdoor_user_id=#{reader.id}")

      marked_unread_nodes(response.body).should eq([recent_node.name])
    end
  end

  it "combines node indicators with the followed-topics filter" do
    author = UserFactory.create
    reader = UserFactory.create
    followed_node = unread_navigation_node("followed-unread")
    unfollowed_node = unread_navigation_node("unfollowed-unread")
    followed = unread_navigation_topic(author, followed_node)
    unfollowed = unread_navigation_topic(author, unfollowed_node)

    SaveTopicFollow.create!(topic_id: followed.id, follower_id: reader.id)

    client = ApiClient.new.headers("HX-Request-Type": "partial")
    response = client.get("/forum?locale=zh-CN&backdoor_user_id=#{reader.id}")

    marked_unread_nodes(response.body).should eq([followed_node.name, unfollowed_node.name].sort)

    response = client.get("/forum?following=true&locale=zh-CN&backdoor_user_id=#{reader.id}")

    marked_unread_nodes(response.body).should eq([followed_node.name])

    response = client.get("/forum?following=true&only_show_unread=true&node=#{unfollowed_node.slug}&locale=zh-CN&backdoor_user_id=#{reader.id}")

    XML.parse_html(response.body).xpath_nodes("//section[@id='forum-topics']//h2/a").should be_empty
    marked_unread_nodes(response.body).should_not contain(unfollowed_node.name)

    TopicReading.mark_as_read(topic_id: followed.id, user_id: reader.id, last_reply_id: nil)

    response = client.get("/forum?following=true&only_show_unread=true&locale=zh-CN&backdoor_user_id=#{reader.id}")

    marked_unread_nodes(response.body).should be_empty
    TopicQuery.new.unread_by(reader.id).id(unfollowed.id).any?.should be_true
  end

  it "updates indicators after marking the displayed topic as read, and shows them again for new replies" do
    author = UserFactory.create
    reader = UserFactory.create
    node = unread_navigation_node("read-from-detail")
    first = unread_navigation_topic(author, node)
    second = unread_navigation_topic(author, node)
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    response = client.get("/forum/#{first.id}?locale=zh-CN&backdoor_user_id=#{reader.id}")

    response.status_code.should eq(200)
    marked_unread_nodes(response.body).should eq([node.name])

    response = client.get("/forum/#{second.id}?locale=zh-CN&backdoor_user_id=#{reader.id}")

    response.status_code.should eq(200)
    marked_unread_nodes(response.body).should be_empty

    CreateRootComment.run!(comment_section: CommentSectionQuery.new.topic_id(first.id).first, user_id: author.id, content: "New reply")

    response = client.get("/forum?locale=zh-CN&backdoor_user_id=#{reader.id}")

    marked_unread_nodes(response.body).should eq([node.name])
  end

  it "does not show unread indicators to guests" do
    author = UserFactory.create
    node = unread_navigation_node("guest-unread")
    topic = unread_navigation_topic(author, node)

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      {"/forum", "/forum/#{topic.id}"}.each do |path|
        response = client.get("#{path}?locale=zh-CN")

        response.status_code.should eq(200)
        marked_unread_nodes(response.body).should be_empty
      end
    end
  end
end
