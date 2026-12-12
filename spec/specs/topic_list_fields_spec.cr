require "../spec_helper"

describe "Topic list fields" do
  it "reads individual ID fields and keeps DISTINCT on the projected node IDs" do
    author = UserFactory.create
    node = SaveNode.create!(name: "IDs", slug: "projected-topic-ids", summary: "IDs", color: "#16a34a", position: 0)
    topics = Array.new(3) do |index|
      CreateTopic.create!(user_id: author.id, node_id: node.id, title: "ID #{index}", content: "Body")
    end
    deleted = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Deleted ID", content: "Body")
    DeleteTopic.delete!(deleted)
    original = TopicQuery.new.node_id(node.id)
    ids = TopicId.from_query(source: original.id.asc_order)
    node_ids = TopicNodeId.from_query(source: original.distinct)

    ids.query.selects.should eq(["\"id\""])
    ids.map(&.id).should eq(topics.map(&.id))
    node_ids.query.selects.should eq(["\"node_id\""])
    node_ids.query.statement.should start_with("SELECT DISTINCT ")
    node_ids.map(&.node_id).should eq([node.id])
    TopicId.ensure_correct_column_mappings!
    TopicNodeId.ensure_correct_column_mappings!
  end

  it "uses the shared conversion with other model and query types" do
    author = UserFactory.create
    original = UserQuery.new.id(author.id).limit(1)
    original_statement = original.query.statement
    users = User.from_query(source: original)

    users.should be_a(User::BaseQuery)
    users.results.map(&.id).should eq([author.id])
    original.query.statement.should eq(original_statement)

    node = SaveNode.create!(name: "Generic", slug: "generic-topic-links", summary: "Links", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Generic link", content: "Body")
    topic_links = TopicLink.from_query(source: TopicQuery.new.id(topic.id))
    topic_list_items_query = TopicListItem.from_query(source: topic_links)

    topic_list_items_query.results.first.title.should eq(topic.title)
    topic_links.query.selects.should eq(["\"id\"", "\"title\""])
  end

  it "reads only link fields while retaining visibility, filters, ordering and pagination" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Links", slug: "topic-links", summary: "Links", color: "#16a34a", position: 0)
    topics = Array.new(3) do |index|
      CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Link #{index}", content: "Long body\n" * 1000)
    end
    deleted = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Deleted", content: "Deleted body")
    DeleteTopic.delete!(deleted)
    original = TopicQuery.new.node_id(node.id).id.desc_order.limit(1).offset(1)
    original_statement = original.query.statement
    topic_links = TopicLink.from_query(source: original)

    topic_links.query.selects.should eq(["\"id\"", "\"title\""])
    topic_links.query.args.should eq(original.query.args)
    topic_links.results.map(&.id).should eq([topics[1].id])
    topic_links.results.first.title.should eq(topics[1].title)
    original.query.statement.should eq(original_statement)
    original.query.statement.should contain("\"topics\".\"content\"")
    TopicListItem.ensure_correct_column_mappings!
    TopicLink.ensure_correct_column_mappings!
  end

  it "batch preloads list associations without reading bodies, HTML or reaction counts" do
    author = UserFactory.create
    replier = UserFactory.create
    node = SaveNode.create!(name: "List", slug: "topic-list-fields", summary: "List", color: "#16a34a", position: 0)
    topics = Array.new(3) do |index|
      CreateTopic.create!(user_id: author.id, node_id: node.id, title: "List #{index}", content: "Long body\n" * 1000)
    end
    section = CommentSectionQuery.new.topic_id(topics.last.id).first
    CreateComment.create!(user_id: replier.id, comment_section_id: section.id, content: "Last reply")
    original = TopicQuery.new.node_id(node.id).id.desc_order
    topic_list_items_query = TopicListItem.from_query(source: original).preload_user.preload_node.preload_last_reply_user

    {"content", "content_html", "reaction_counts", "score", "updated_at"}.each do |column|
      topic_list_items_query.query.statement.should_not contain("\"topics\".\"#{column}\"")
    end

    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    Avram::Events::QueryEvent.logged_events.clear

    Avram.temp_config(lazy_load_enabled: false) do
      topic_list_items = topic_list_items_query.results

      topic_list_items.map(&.id).should eq(topics.reverse.map(&.id))
      topic_list_items.each do |topic_list_item|
        topic_list_item.user.id.should eq(author.id)
        topic_list_item.node.id.should eq(node.id)
        topic_list_item.pinned?.should be_false
        topic_list_item.closed?.should be_false
      end
      topic_list_items.first.last_reply_user.not_nil!.id.should eq(replier.id)
      topic_list_items.first.replies_count.should eq(1)
      topic_list_items.last.last_reply_user.should be_nil
    end

    Avram::Events::QueryEvent.logged_events.size.should eq(4)
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.logged_events.clear
  end

  it "uses narrow queries for the list and cards but still reads the body on topic details" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Page", slug: "topic-page-fields", summary: "Page", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Visible title", content: "Unique body for topic details")
    TopicQuery.new.id(topic.id).update(pinned_at: Time.utc, closed_at: Time.utc)

    test_mode = Pulsar.test_mode_enabled?
    Pulsar.test_mode_enabled = true
    Avram::Events::QueryEvent.logged_events.clear

    response = ApiClient.new.get("/forum")
    queries = Avram::Events::QueryEvent.logged_events.map(&.query).select do |sql|
      sql.starts_with?("SELECT") && sql.includes?("FROM topics")
    end

    response.status_code.should eq(200)
    queries.size.should eq(3)
    queries.each do |sql|
      sql.should_not contain("\"topics\".\"content\"")
      sql.should_not contain("\"topics\".\"content_html\"")
      sql.should_not contain("\"topics\".\"reaction_counts\"")
    end
    document = XML.parse_html(response.body)
    document.xpath_node("//section[@id='forum-pinned-topics']//a").not_nil!.content.should eq(topic.title)
    document.xpath_node("//section[@id='forum-latest-topics']//a").not_nil!.content.should eq(topic.title)
    item = document.xpath_node("//section[@id='forum-topics']//article").not_nil!
    item.content.should contain("置顶")
    item.content.should contain("关闭")

    response = ApiClient.new.get("/forum/#{topic.id}")

    response.status_code.should eq(200)
    response.body.should contain(topic.content)
  ensure
    Pulsar.test_mode_enabled = test_mode if test_mode.is_a?(Bool)
    Avram::Events::QueryEvent.logged_events.clear
  end
end
