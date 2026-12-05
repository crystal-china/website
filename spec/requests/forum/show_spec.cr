require "timecop"
require "../../spec_helper"

private def create_view_count_topic(slug : String) : Topic
  author = UserFactory.create
  node = SaveNode.create!(name: slug, slug: slug, summary: "Views", color: "#16a34a", position: 0)

  CreateTopic.create!(user_id: author.id, node_id: node.id, title: slug, content: "Topic body")
end

describe Forum::Show do
  around_each do |example|
    VIEW_COUNT_CACHE.clear

    example.run
  ensure
    VIEW_COUNT_CACHE.clear
  end

  it "counts each IP once across full and partial visits and displays the new count immediately" do
    topic = create_view_count_topic("topic-views")
    client = ApiClient.new.headers("X-Forwarded-For": "192.0.2.1")
    path = "/forum/#{topic.id}"
    response = client.get("#{path}?locale=en")
    metadata = XML.parse_html(response.body).xpath_node("//article/header/div/p").not_nil!

    response.status_code.should eq(200)
    metadata.content.should contain("1 view")
    topic.reload.view_count.should eq(1)

    client.headers("HX-Request-Type": "partial")
    response = client.get("#{path}?following=true&only_show_unread=true&locale=zh-CN")
    metadata = XML.parse_html(response.body).xpath_node("//article/header/div/p").not_nil!

    response.status_code.should eq(200)
    response.body.should_not contain("<!DOCTYPE")
    metadata.content.should contain("1次阅读")
    topic.reload.view_count.should eq(1)

    response = ApiClient.new.headers("X-Forwarded-For": "192.0.2.2").get("#{path}?locale=en")
    metadata = XML.parse_html(response.body).xpath_node("//article/header/div/p").not_nil!

    response.status_code.should eq(200)
    metadata.content.should contain("2 views")

    other_topic = create_view_count_topic("other-topic-views")

    client.get("/forum/#{other_topic.id}").status_code.should eq(200)
    other_topic.reload.view_count.should eq(1)

    response = client.get("/forum?locale=en")
    topic_path = Forum::Show.with(id: topic.id, following: false, only_show_unread: false, order_by: "desc").path
    item = XML.parse_html(response.body).xpath_node("//section[@id='forum-topics']//article[.//h2/a[@href='#{topic_path}']]").not_nil!
    reloaded_topic = topic.reload

    response.status_code.should eq(200)
    item.content.should contain("2 views")
    reloaded_topic.view_count.should eq(2)
    reloaded_topic.updated_at.should eq(topic.updated_at)
    reloaded_topic.last_active_at.should eq(topic.last_active_at)
    reloaded_topic.edited_at.should be_nil
    reloaded_topic.last_reply_id.should be_nil
  end

  it "counts the same IP again after thirty minutes" do
    topic = create_view_count_topic("expired-topic-views")
    client = ApiClient.new.headers("X-Forwarded-For": "192.0.2.1")
    at = Time.utc

    Timecop.freeze(at) do
      client.get("/forum/#{topic.id}").status_code.should eq(200)
    end

    Timecop.freeze(at + 29.minutes) do
      client.get("/forum/#{topic.id}").status_code.should eq(200)
      topic.reload.view_count.should eq(1)
    end

    Timecop.freeze(at + 30.minutes) do
      client.get("/forum/#{topic.id}").status_code.should eq(200)
      topic.reload.view_count.should eq(2)
    end
  end

  it "does not count inaccessible topics" do
    topic = create_view_count_topic("deleted-topic-views")

    DeleteTopic.delete!(topic)

    ApiClient.new.get("/forum/#{topic.id}").status_code.should eq(404)
    ApiClient.new.get("/forum/0").status_code.should eq(404)
    TopicQuery.new.only_soft_deleted.id(topic.id).first.view_count.should eq(0)
  end
end
