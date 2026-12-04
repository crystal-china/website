require "../spec_helper"

private def topic_with_sorting_score(*, author : User, node : Node, title : String, score : Int32) : Topic
  topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: title, content: "Body")
  counts = topic.reaction_counts

  if score.negative?
    counts.👎 = -score
  else
    counts.👍 = score
  end

  UpdateTopicReactionCounts.update!(topic, reaction_counts: counts)
end

private def sorted_list_topic_ids(*, document : XML::Node) : Array(Int64)
  document.xpath_nodes("//section[@id='forum-topics']//h2/a").map do |link|
    URI.parse(link["href"]).path.split('/').last.to_i64
  end
end

describe "Topic sorting" do
  it "sorts normal topics while keeping pins independent and excluding soft-deleted topics" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Sorting", slug: "topic-sorting", summary: "Topics", color: "#16a34a", position: 0)
    topics = [2, 5, 5, -1].map_with_index do |score, index|
      topic_with_sorting_score(author: author, node: node, title: "Topic #{index}", score: score)
    end
    hidden = topic_with_sorting_score(author: author, node: node, title: "Deleted high score", score: 999)
    DeleteTopic.delete!(hidden)
    section = CommentSectionQuery.new.topic_id(topics.first.id).first
    CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "New activity")
    TopicQuery.new.id(topics[1].id).update(pinned_at: Time.utc - 2.hours)
    TopicQuery.new.id(topics[2].id).update(pinned_at: Time.utc - 1.hour)

    {
      ""      => [topics[0], topics[3], topics[2], topics[1]],
      "desc"  => [topics[0], topics[3], topics[2], topics[1]],
      "asc"   => topics,
      "score" => [topics[2], topics[1], topics[0], topics[3]],
    }.each do |order, expected|
      {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
        path = order.empty? ? "/forum" : "/forum?order_by=#{order}"
        response = client.get(path)
        document = XML.parse_html(response.body)
        selector = document.xpath_node("//div[@id='forum-topic-sort']").not_nil!
        selected = selector.xpath_node("./a[contains(@class, 'segmented-option-active')]").not_nil!

        response.status_code.should eq(200)
        sorted_list_topic_ids(document: document).should eq(expected.map(&.id))
        selector.xpath_nodes("./a").map(&.content).should eq(["最新", "高赞", "最早"])
        selector.xpath_nodes("./a").map { |link| URI.parse(link["href"]).query_params["order_by"] }.should eq(["desc", "score", "asc"])
        selected.content.should eq(order == "asc" ? "最早" : (order == "score" ? "高赞" : "最新"))
        document.xpath_nodes("//section[@id='forum-pinned-topics']//li/a").map(&.["title"]).should eq([topics[2].title, topics[1].title])
        document.xpath_node("//section[@id='forum-topics']").not_nil!.content.should_not contain(hidden.title)
        selector.xpath_node("ancestor::div[@*[name()='hx-target:inherited']]").not_nil!["hx-target:inherited"].should eq("#forum-content")

        document.xpath_nodes("//aside/nav//a | //section[@id='forum-topics']//h2/a | //section[@id='forum-pinned-topics']//li/a").each do |link|
          query = URI.parse(link["href"]).query_params
          query["order_by"].should eq(order.empty? ? "desc" : order)
          query["following"].should eq("false")
          query["only_show_unread"].should eq("false")
        end

        selector.xpath_nodes("./a").each do |link|
          query = URI.parse(link["href"]).query_params
          query["following"].should eq("false")
          query["only_show_unread"].should eq("false")
        end
      end
    end
  end

  it "keeps ordering and filters across pagination, node links, topic details and filter switches" do
    author = UserFactory.create
    reader = UserFactory.create
    node = SaveNode.create!(name: "Filtered", slug: "sorted-filter", summary: "Filtered topics", color: "#16a34a", position: 0)
    other_node = SaveNode.create!(name: "Outside", slug: "sorted-outside", summary: "Other topics", color: "#0284c7", position: 1)
    topics = (App::DEFAULT_PER_PAGE + 2).times.map do |index|
      topic = topic_with_sorting_score(author: author, node: node, title: "Filtered #{index}", score: index % 4 - 1)
      SaveTopicFollow.create!(topic_id: topic.id, follower_id: reader.id)
      topic
    end.to_a
    outside = topic_with_sorting_score(author: author, node: other_node, title: "Outside", score: 999)
    SaveTopicFollow.create!(topic_id: outside.id, follower_id: reader.id)
    expected = topics.sort_by { |topic| {-topic.score, -topic.id} }
    path = "/forum?node=#{node.slug}&following=true&only_show_unread=true&order_by=score&backdoor_user_id=#{reader.id}"
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    response = client.get(path)
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    sorted_list_topic_ids(document: document).should eq(expected.first(App::DEFAULT_PER_PAGE).map(&.id))
    next_page = document.xpath_node("//section[@id='forum-topics']//nav/a").not_nil!["href"]
    next_query = URI.parse(next_page).query_params

    next_query["order_by"].should eq("score")
    next_query["node"].should eq(node.slug)
    next_query["following"].should eq("true")
    next_query["only_show_unread"].should eq("true")
    next_query["page"].should eq("2")

    response = client.get(next_page)
    document = XML.parse_html(response.body)
    response.status_code.should eq(200)
    sorted_list_topic_ids(document: document).should eq(expected.skip(App::DEFAULT_PER_PAGE).map(&.id))

    document.xpath_nodes("//header[@id='forum-list-header']//a").reject { |link| link["href"] == "/forum/new" }.each do |link|
      query = URI.parse(link["href"]).query_params
      query["node"].should eq(node.slug)
      query["page"]?.should be_nil
    end
    document.xpath_nodes("//header[@id='forum-list-header']//div[@class='segmented-control']/a").each do |link|
      URI.parse(link["href"]).query_params["order_by"].should eq("score")
    end

    filters = document.xpath_nodes("//header[@id='forum-list-header']//div[@class='segmented-control']")
    all_topics_path = filters[0].xpath_node("./a[1]").not_nil!["href"]
    all_read_states_path = filters[1].xpath_node("./a[1]").not_nil!["href"]
    URI.parse(all_topics_path).query_params["following"].should eq("false")
    URI.parse(all_topics_path).query_params["only_show_unread"].should eq("true")
    URI.parse(all_read_states_path).query_params["only_show_unread"].should eq("false")
    URI.parse(all_read_states_path).query_params["following"].should eq("true")

    document.xpath_nodes("//div[@id='forum-topic-sort']/a").each do |link|
      query = URI.parse(link["href"]).query_params
      query["following"].should eq("true")
      query["only_show_unread"].should eq("true")
    end
    document.xpath_nodes("//aside/nav//a").each do |link|
      URI.parse(link["href"]).query_params["order_by"].should eq("score")
    end

    topic_path = document.xpath_node("//section[@id='forum-topics']//h2/a").not_nil!["href"]
    URI.parse(topic_path).query_params["order_by"].should eq("score")
    response = client.get("#{topic_path}&backdoor_user_id=#{reader.id}")
    document = XML.parse_html(response.body)
    response.status_code.should eq(200)
    document.xpath_nodes("//aside/nav//a").each do |link|
      URI.parse(link["href"]).query_params["order_by"].should eq("score")
    end
    category = document.xpath_node("//article/header/div/p/a").not_nil!["href"]
    query = URI.parse(category).query_params
    query["order_by"].should eq("score")
    query["node"].should eq(node.slug)
    query["following"].should eq("true")
    query["only_show_unread"].should eq("true")
    document.xpath_node("//article/header//button[contains(@script, 'go back')]").not_nil!["script"].should contain("order_by=score")
  end

  it "rejects unknown sort values and translates the selector" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Validation", slug: "sorting-validation", summary: "Topics", color: "#16a34a", position: 0)
    topic = topic_with_sorting_score(author: author, node: node, title: "Validation", score: 0)

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      client.get("/forum?order_by=unknown").status_code.should eq(400)
      client.get("/forum/#{topic.id}?order_by=unknown").status_code.should eq(400)
    end

    response = ApiClient.new.get("/forum?locale=en&order_by=score")
    document = XML.parse_html(response.body)
    selector = document.xpath_node("//div[@id='forum-topic-sort']").not_nil!
    response.status_code.should eq(200)
    selector.xpath_nodes("./a").map(&.content).should eq(["Newest", "Top", "Oldest"])
    selector.xpath_node("./a[contains(@class, 'segmented-option-active')]").not_nil!.content.should eq("Top")
  end
end
