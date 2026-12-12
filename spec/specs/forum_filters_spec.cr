require "../spec_helper"

describe Forum::Filters do
  it "shares filter parameters between list and topic paths for every combination" do
    {"desc", "score", "asc"}.each do |order|
      8.times do |mask|
        following = mask.bit(0) == 1
        unread = mask.bit(1) == 1
        unanswered = mask.bit(2) == 1
        filters = Forum::Filters.new(
          node_slug: "general",
          following: following,
          only_show_unread: unread,
          order_by: order,
          only_show_unanswered: unanswered
        )
        list = URI.parse(filters.index_path)
        topic = URI.parse(filters.topic_path(id: 1234_i64))

        list.path.should eq("/forum")
        topic.path.should eq("/forum/1234")
        topic.query_params.should eq(list.query_params)
        list.query_params["node"].should eq("general")
        list.query_params["following"]?.should eq(following ? "true" : nil)
        list.query_params["only_show_unread"]?.should eq(unread ? "true" : nil)
        list.query_params["only_show_unanswered"]?.should eq(unanswered ? "true" : nil)
        list.query_params["order_by"]?.should eq(order == "desc" ? nil : order)
        list.query_params["page"]?.should be_nil
        filters.filtered?.should eq(mask != 0)
      end
    end
  end

  it "changes navigation destinations without mutating the current filters" do
    filters = Forum::Filters.new(
      node_slug: "general",
      following: true,
      only_show_unread: true,
      order_by: "score",
      only_show_unanswered: true
    )

    URI.parse(filters.index_path(node: nil)).query_params["node"]?.should be_nil
    URI.parse(filters.index_path(node: "help")).query_params["node"].should eq("help")
    URI.parse(filters.index_path(order_by: "asc")).query_params["order_by"].should eq("asc")
    URI.parse(filters.index_path(order_by: "desc")).query_params["order_by"]?.should be_nil
    URI.parse(filters.index_path(node: "")).query_params["node"]?.should be_nil
    URI.parse(filters.topic_path(id: 1234_i64, node: nil)).query_params["node"]?.should be_nil
    URI.parse(filters.topic_path(id: 1234_i64, node: "help")).query_params["node"].should eq("help")
    URI.parse(filters.topic_path(id: 1234_i64, node: "")).query_params["node"]?.should be_nil

    filters.node_slug.should eq("general")
    filters.order_by.should eq("score")
    filters.following?.should be_true
    filters.only_show_unread?.should be_true
    filters.only_show_unanswered?.should be_true
  end

  it "does not treat node selection or sorting alone as a filtered total" do
    Forum::Filters.new.filtered?.should be_false
    Forum::Filters.new(node_slug: "general", order_by: "score").filtered?.should be_false
  end

  it "omits false flags, empty strings and the default sorting from generated paths" do
    defaults = Forum::Filters.new

    defaults.index_path.should eq("/forum")
    defaults.topic_path(id: 1234_i64).should eq("/forum/1234")
    Forum::Filters.new(node_slug: "", order_by: "").index_path.should eq("/forum")
    Forum::Filters.new(node_slug: "", order_by: "").topic_path(id: 1234_i64).should eq("/forum/1234")
    Forum::Filters.new(node_slug: "general", following: true, order_by: "score").index_path.should eq("/forum?node=general&following=true&order_by=score")

    defaults.node_slug.should be_nil
    defaults.order_by.should eq("desc")
    defaults.following?.should be_false
  end

  it "uses the same omission rules in checkbox forms and accepts old explicit defaults" do
    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      {"/forum", "/forum?node=&following=false&only_show_unread=false&order_by=desc&only_show_unanswered=false"}.each do |path|
        response = client.get(path)
        document = XML.parse_html(response.body)
        form = document.xpath_node("//header[@id='forum-list-header']//form").not_nil!

        response.status_code.should eq(200)
        form["hx-get"].should eq("/forum")
        form.xpath_node(".//input[@name='node']").should be_nil
        form.xpath_node(".//input[@name='order_by']").should be_nil
        form.xpath_nodes(".//input[@type='checkbox'][@checked]").should be_empty
        document.xpath_node("//div[@id='forum-topic-sort']/a[1]").not_nil!["href"].should eq("/forum")
      end

      {"asc", "score"}.each do |order|
        response = client.get("/forum?order_by=#{order}")
        document = XML.parse_html(response.body)
        document.xpath_node("//header[@id='forum-list-header']//input[@name='order_by']").not_nil!["value"].should eq(order)
      end
    end
  end

  it "preserves browsing state through lists, latest topics, details and node links" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Selected", slug: "filter-selected", summary: "Filters", color: "#0284c7", position: 0)
    other = SaveNode.create!(name: "Other", slug: "filter-other", summary: "Filters", color: "#16a34a", position: 1)
    listed_topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Listed", content: "Body")
    outside_topic = CreateTopic.create!(user_id: author.id, node_id: other.id, title: "Outside", content: "Body")
    filters = Forum::Filters.new(node_slug: node.slug, following: true, only_show_unread: true, order_by: "score", only_show_unanswered: true)

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      reader = UserFactory.create
      SaveTopicFollow.create!(topic_id: listed_topic.id, follower_id: reader.id)
      response = client.get("#{filters.index_path}&backdoor_user_id=#{reader.id}")
      document = XML.parse_html(response.body)
      list = document.xpath_node("//section[@id='forum-topics']").not_nil!
      form = document.xpath_node("//header[@id='forum-list-header']//form").not_nil!

      response.status_code.should eq(200)
      list.xpath_nodes(".//h2/a").map(&.content).should eq([listed_topic.title])
      list.xpath_node(".//h2/a").not_nil!["href"].should eq(filters.topic_path(id: listed_topic.id))
      form.xpath_nodes(".//input[@type='checkbox'][@checked]").map(&.["name"]).should eq(["following", "only_show_unread", "only_show_unanswered"])
      form.xpath_node(".//input[@name='node']").not_nil!["value"].should eq(node.slug)
      form.xpath_node(".//input[@name='order_by']").not_nil!["value"].should eq("score")
      form.xpath_node(".//input[@name='page']").should be_nil

      latest_link = document.xpath_nodes("//section[@id='forum-latest-topics']//a").find!(&.content.includes?(outside_topic.title))
      latest_link["href"].should eq(filters.topic_path(id: outside_topic.id))

      response = client.get("#{latest_link["href"]}&backdoor_user_id=#{reader.id}")
      document = XML.parse_html(response.body)
      navigation = document.xpath_node("//aside[nav]/nav").not_nil!
      active = navigation.xpath_node(".//a[contains(@class, 'bg-gray-900')]").not_nil!

      response.status_code.should eq(200)
      active["href"].should eq(filters.index_path)
      navigation.xpath_node(".//li[1]/a").not_nil!["href"].should eq(filters.index_path(node: nil))
      document.xpath_node("//article/header/div/p/a").not_nil!["href"].should eq(filters.index_path(node: other.slug))
      document.xpath_node("//button[contains(@script, 'go back')]").not_nil!["script"].should contain(filters.index_path.to_json)
      document.xpath_node("//head/link[@rel='canonical']").not_nil!["href"].should eq("#{Lucky::RouteHelper.settings.base_uri}/forum/#{outside_topic.id}")
    end
  end

  it "keeps guest filter restrictions and sort validation in the actions" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Public", slug: "filter-public", summary: "Filters", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Public", content: "Body")

    ApiClient.new.get("/forum?only_show_unanswered=true").status_code.should eq(200)
    {"following", "only_show_unread"}.each do |name|
      ApiClient.new.get("/forum?#{name}=true").status_code.should eq(303)
      ApiClient.new.headers("HX-Request-Type": "partial").get("/forum?#{name}=true").status_code.should eq(401)
    end
    ApiClient.new.get("/forum?order_by=unknown").status_code.should eq(400)
    ApiClient.new.get("/forum/#{topic.id}?order_by=unknown").status_code.should eq(400)
  end

  it "drops unknown node slugs from list navigation but retains the detail fallback" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Existing", slug: "filter-existing", summary: "Filters", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Existing", content: "Body")
    filters = Forum::Filters.new(node_slug: "unknown-node")

    response = ApiClient.new.get(filters.index_path)
    document = XML.parse_html(response.body)
    document.xpath_node("//header[@id='forum-list-header']//input[@name='node']").should be_nil
    document.xpath_node("//section[@id='forum-topics']//h2/a").not_nil!["href"].should eq(Forum::Filters.new.topic_path(id: topic.id))

    response = ApiClient.new.get(filters.topic_path(id: topic.id))
    document = XML.parse_html(response.body)
    document.xpath_node("//button[contains(@script, 'go back')]").not_nil!["script"].should contain(filters.index_path.to_json)
    document.xpath_node("//section[@id='forum-latest-topics']//a").not_nil!["href"].should eq(Forum::Filters.new.topic_path(id: topic.id))
  end
end
