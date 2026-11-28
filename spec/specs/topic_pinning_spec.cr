require "../spec_helper"
require "timecop"

private def pinning_topic_ids(*, body : String, section_id : String = "forum-topics") : Array(Int64)
  XML.parse_html(body).xpath_nodes("//section[@id='#{section_id}']//a[starts-with(@href, '/forum/')]").map do |link|
    URI.parse(link["href"]).path.split('/').last.to_i64
  end
end

describe "Topic pinning" do
  around_each do |example|
    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      example.run
    end
  end

  it "creates a partial pin index and rolls back without removing the activity indexes" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA topic_pinning_migration_spec"
      AppDatabase.exec "SET LOCAL search_path TO topic_pinning_migration_spec"
      AppDatabase.exec "CREATE TABLE topics (id bigint PRIMARY KEY, node_id bigint, last_active_at timestamptz NOT NULL)"
      AppDatabase.exec "CREATE INDEX topics_last_active_at_id_index ON topics (last_active_at, id)"
      AppDatabase.exec "CREATE INDEX topics_node_id_last_active_at_id_index ON topics (node_id, last_active_at, id)"

      migration = AddTopicPinning::V20261128150000.new

      migration.migrate
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      indexes = AppDatabase.query_all("SELECT indexdef FROM pg_indexes WHERE schemaname = 'topic_pinning_migration_spec'", as: String)

      indexes.count(&.includes?("pinned_at")).should eq(1)
      indexes.any? { |index| index.includes?("topics_pinned_at_index") && index.includes?("(pinned_at) WHERE (pinned_at IS NOT NULL)") }.should be_true

      migration.reset_prepared_statements
      migration.rollback
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      index_names = AppDatabase.query_all("SELECT indexname FROM pg_indexes WHERE schemaname = 'topic_pinning_migration_spec'", as: String)

      index_names.sort.should eq(["topics_last_active_at_id_index", "topics_node_id_last_active_at_id_index", "topics_pkey"])
      AppDatabase.query_one("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = 'topic_pinning_migration_spec' AND table_name = 'topics' AND column_name = 'pinned_at'", as: Int64).should eq(0)

      AppDatabase.rollback
    end
  end

  it "lets admins set an explicit pin state without changing activity, content, counters, notifications or read positions" do
    admin = UserFactory.create &.role(User::Role::Admin)
    author = UserFactory.create
    node = SaveNode.create!(name: "Pinning", slug: "pinning", summary: "Topics", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Pin this topic", content: "Body")
    read = TopicReadQuery.new.topic_id(topic.id).user_id(author.id).first
    notification_count = NotificationQuery.new.select_count
    original = {topic.last_active_at, topic.last_reply_id, topic.replies_count, topic.view_count, topic.edited_at, topic.content_html}
    pinned = SetTopicPin.run!(topic_id: topic.id, actor: admin, pinned: true).not_nil!

    pinned.pinned?.should be_true
    pinned.pinned_at.should_not be_nil
    {pinned.last_active_at, pinned.last_reply_id, pinned.replies_count, pinned.view_count, pinned.edited_at, pinned.content_html}.should eq(original)
    node.reload.topics_count.should eq(1)
    Space::BaseQuery.find(Space::DEFAULT_ID).topics_count.should eq(1)
    author.reload.topics_count.should eq(1)
    NotificationQuery.new.select_count.should eq(notification_count)
    read.reload.last_read_at.should eq(read.last_read_at)
    read.reload.last_read_reply_id.should eq(read.last_read_reply_id)

    repeated = SetTopicPin.run!(topic_id: topic.id, actor: admin, pinned: true).not_nil!

    repeated.pinned_at.should eq(pinned.pinned_at)
    repeated.updated_at.should eq(pinned.updated_at)

    unpinned = SetTopicPin.run!(topic_id: topic.id, actor: admin, pinned: false).not_nil!

    unpinned.pinned?.should be_false
    unpinned.pinned_at.should be_nil
    unpinned.last_active_at.should eq(topic.last_active_at)
    SetTopicPin.run!(topic_id: topic.id, actor: admin, pinned: false).not_nil!.updated_at.should eq(unpinned.updated_at)
  end

  it "rejects ordinary authors and replaces only the admin pin button using the requested state" do
    admin = UserFactory.create &.role(User::Role::Admin)
    author = UserFactory.create
    node = SaveNode.create!(name: "Permissions", slug: "pin-permissions", summary: "Topics", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Protected pin", content: "Body")
    path = "/admin/topics/#{topic.id}/pin"

    SetTopicPin.run(topic_id: topic.id, actor: author, pinned: true) do |operation, result|
      operation.rejection_reason.should eq(SetTopicPin::RejectionReason::ActorForbidden)
      result.should be_nil
    end

    client = ApiClient.new

    client.post(path, pinned: true).status_code.should eq(303)
    client.post("#{path}?backdoor_user_id=#{author.id}", pinned: true).status_code.should eq(404)
    topic.reload.pinned?.should be_false

    {"en" => {"Pin topic", "Unpin topic"}, "zh-CN" => {"置顶主题", "取消置顶"}}.each do |locale, labels|
      response = client.get("/admin/topics?backdoor_user_id=#{admin.id}&locale=#{locale}")
      row = XML.parse_html(response.body).xpath_node("//tbody/tr[td/a[@href='/forum/#{topic.id}']]").not_nil!
      button = row.xpath_node(".//button[contains(@hx-post, '#{path}')]").not_nil!

      button["title"].should eq(labels[0])
      URI.parse(button["hx-post"]).query_params["pinned"].should eq("true")

      response = client.post("#{path}?backdoor_user_id=#{admin.id}&locale=#{locale}", pinned: true)
      document = XML.parse_html(response.body)
      button = document.xpath_node("//button").not_nil!

      response.status_code.should eq(200)
      response.headers["HX-Redirect"]?.should be_nil
      response.headers["HX-Push-Url"]?.should be_nil
      document.xpath_node("//main | //hx-partial").should be_nil
      button["title"].should eq(labels[1])
      button["hx-target"].should eq("this")
      button["hx-swap"].should eq("outerHTML show:none")
      button["hx-push-url"].should eq("false")
      button["hx-disable"].should eq("this")
      button.xpath_node("./img").not_nil!["src"].should contain("/svgs/actions/pinned")
      URI.parse(button["hx-post"]).query_params["pinned"].should eq("false")
      topic.reload.pinned?.should be_true

      client.post("#{path}?backdoor_user_id=#{admin.id}", pinned: false).status_code.should eq(200)
      topic.reload.pinned?.should be_false
    end

    DeleteTopic.delete!(topic)

    client.post("#{path}?backdoor_user_id=#{admin.id}", pinned: true).status_code.should eq(404)
    client.post("/admin/topics/#{Int64::MAX}/pin?backdoor_user_id=#{admin.id}", pinned: true).status_code.should eq(404)
    TopicQuery.new.only_soft_deleted.id(topic.id).first.pinned?.should be_false
  end

  it "shows pins in a separate area while keeping ordinary activity order and respecting nodes" do
    admin = UserFactory.create &.role(User::Role::Admin)
    node = SaveNode.create!(name: "Selected", slug: "pin-selected", summary: "Topics", color: "#16a34a", position: 0)
    other_node = SaveNode.create!(name: "Other", slug: "pin-other", summary: "Topics", color: "#0284c7", position: 1)
    first_pin = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "置顶标题" * 25, content: "Body")
    second_pin = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Second pin", content: "Body")
    ordinary = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Ordinary", content: "Body")
    active = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Active", content: "Body")
    outside = CreateTopic.create!(user_id: admin.id, node_id: other_node.id, title: "Outside pin", content: "Body")
    now = Time.utc

    TopicQuery.new.id(active.id).update(last_active_at: now + 1.minute)

    Timecop.freeze(now) do
      SetTopicPin.run!(topic_id: first_pin.id, actor: admin, pinned: true)
    end

    Timecop.freeze(now + 1.second) do
      SetTopicPin.run!(topic_id: second_pin.id, actor: admin, pinned: true)
      SetTopicPin.run!(topic_id: outside.id, actor: admin, pinned: true)
    end

    response = ApiClient.new.get("/forum")

    response.status_code.should eq(200)
    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([outside.id, second_pin.id, first_pin.id])
    pinning_topic_ids(body: response.body).should eq([active.id, outside.id, ordinary.id, second_pin.id, first_pin.id])
    XML.parse_html(response.body).xpath_nodes("//section[@id='forum-topics']//h2/span").count(&.content.==("置顶")).should eq(3)
    pinned_region = XML.parse_html(response.body).xpath_node("//section[@id='forum-pinned-topics']").not_nil!

    pinned_region.xpath_node("./h2").not_nil!.content.should eq("置顶")
    pinned_region.xpath_nodes("./ul/li").size.should eq(3)
    pinned_region.xpath_node(".//article | .//time | .//p").should be_nil
    pinned_region.xpath_node("./ul/li/span").not_nil!.content.should eq("##{outside.id}")
    long_title_link = pinned_region.xpath_node(".//a[@title='#{first_pin.title}']").not_nil!

    long_title_link.xpath_node("./span[contains(@class, 'truncate')]").not_nil!.content.should eq(first_pin.title)

    response = ApiClient.new.get("/forum?node=#{node.slug}")

    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([second_pin.id, first_pin.id])
    pinning_topic_ids(body: response.body).should eq([active.id, ordinary.id, second_pin.id, first_pin.id])

    SetTopicPin.run!(topic_id: first_pin.id, actor: admin, pinned: false)
    response = ApiClient.new.get("/forum?node=#{node.slug}")

    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([second_pin.id])
    pinning_topic_ids(body: response.body).should eq([active.id, ordinary.id, second_pin.id, first_pin.id])

    SetTopicPin.run!(topic_id: second_pin.id, actor: admin, pinned: false)
    response = ApiClient.new.get("/forum?node=#{node.slug}")

    XML.parse_html(response.body).xpath_node("//section[@id='forum-pinned-topics']").should be_nil
  end

  it "only filters pins by node while keeping unread, seven-day and following filters on the ordinary list" do
    admin = UserFactory.create &.role(User::Role::Admin)
    reader = UserFactory.create
    node = SaveNode.create!(name: "Filters", slug: "pin-filters", summary: "Topics", color: "#16a34a", position: 0)
    other_node = SaveNode.create!(name: "Outside", slug: "pin-outside", summary: "Topics", color: "#0284c7", position: 1)
    pinned = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Recent unread pin", content: "Body")
    ordinary = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Recent unread", content: "Body")
    expired = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Expired pin", content: "Body")
    read = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Read pin", content: "Body")
    unfollowed = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Unfollowed pin", content: "Body")
    outside = CreateTopic.create!(user_id: admin.id, node_id: other_node.id, title: "Outside pin", content: "Body")

    [pinned, expired, read, unfollowed, outside].each do |topic|
      SetTopicPin.run!(topic_id: topic.id, actor: admin, pinned: true)
    end

    [pinned, ordinary, expired, read, outside].each do |topic|
      SaveTopicFollow.create!(topic_id: topic.id, follower_id: reader.id)
    end

    TopicQuery.new.id(expired.id).update(last_active_at: Time.utc - 8.days)
    TopicReading.mark_as_read(topic_id: read.id, user_id: reader.id, last_reply_id: nil)

    response = ApiClient.new.get("/forum?node=#{node.slug}&following=true&only_show_unread=true&backdoor_user_id=#{reader.id}")

    response.status_code.should eq(200)
    pinning_topic_ids(body: response.body).should eq([ordinary.id, pinned.id])
    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([unfollowed.id, read.id, expired.id, pinned.id])
    pinned_region = XML.parse_html(response.body).xpath_node("//section[@id='forum-pinned-topics']").not_nil!

    pinned_region.xpath_nodes(".//a/span[@title='未读']").size.should eq(3)
    read_link = pinned_region.xpath_node(".//a[contains(@href, '/forum/#{read.id}?')]").not_nil!

    read_link.xpath_node("./span[@title='未读']").should be_nil
    URI.parse(read_link["href"]).query_params["node"].should eq(node.slug)
    URI.parse(read_link["href"]).query_params["following"].should eq("true")
    URI.parse(read_link["href"]).query_params["only_show_unread"].should eq("true")
    TopicReadQuery.new.user_id(reader.id).select_count.should eq(1)

    response = ApiClient.new.get("/forum?node=#{node.slug}&following=true&backdoor_user_id=#{reader.id}")

    pinning_topic_ids(body: response.body).should eq([read.id, ordinary.id, pinned.id, expired.id])
    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([unfollowed.id, read.id, expired.id, pinned.id])

    response = ApiClient.new.get("/forum?node=#{node.slug}&only_show_unread=true&backdoor_user_id=#{reader.id}")

    pinning_topic_ids(body: response.body).should eq([unfollowed.id, ordinary.id, pinned.id])
    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([unfollowed.id, read.id, expired.id, pinned.id])

    DeleteTopic.delete!(pinned)
    response = ApiClient.new.get("/forum?node=#{node.slug}&following=true&only_show_unread=true&backdoor_user_id=#{reader.id}")

    pinning_topic_ids(body: response.body).should eq([ordinary.id])
    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([unfollowed.id, read.id, expired.id])

    TopicReading.mark_as_read(topic_id: ordinary.id, user_id: reader.id, last_reply_id: nil)
    response = ApiClient.new.get("/forum?node=#{node.slug}&following=true&only_show_unread=true&backdoor_user_id=#{reader.id}")

    pinning_topic_ids(body: response.body).should be_empty
    pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([unfollowed.id, read.id, expired.id])
    XML.parse_html(response.body).xpath_node("//section[@id='forum-topics']").not_nil!.content.should contain("没有符合条件的未读主题")
  end

  it "keeps normal pagination unchanged and shows all pins on every full or partial list page" do
    admin = UserFactory.create &.role(User::Role::Admin)
    reader = UserFactory.create
    node = SaveNode.create!(name: "Pagination", slug: "pin-pages", summary: "Topics", color: "#16a34a", position: 0)
    topics = Array.new(App::DEFAULT_PER_PAGE + 1) do |index|
      topic = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Paged pin #{index}", content: "Body")

      SaveTopicFollow.create!(topic_id: topic.id, follower_id: reader.id)

      topic
    end

    SetTopicPin.run!(topic_id: topics.first.id, actor: admin, pinned: true)

    {"", "&following=true&only_show_unread=true"}.each do |filters|
      path = "/forum?node=#{node.slug}&backdoor_user_id=#{reader.id}#{filters}"
      response = ApiClient.new.get(path)
      ids = pinning_topic_ids(body: response.body)

      ids.should eq(topics.reverse.first(App::DEFAULT_PER_PAGE).map(&.id))
      pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([topics.first.id])
      XML.parse_html(response.body).xpath_node("//section[@id='forum-topics']").not_nil!.content.should contain("第 1 / 2 页")

      [ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")].each do |client|
        response = client.get("#{path}&page=2")

        response.status_code.should eq(200)
        pinning_topic_ids(body: response.body).should eq([topics.first.id])
        pinning_topic_ids(body: response.body, section_id: "forum-pinned-topics").should eq([topics.first.id])
        XML.parse_html(response.body).xpath_node("//section[@id='forum-topics']").not_nil!.content.should contain("第 2 / 2 页")
      end
    end
  end
end
