require "../spec_helper"

private def discovery_node(slug : String = "discovery") : Node
  SaveNode.create!(name: slug, slug: slug, summary: "Discovery", color: "#0284c7", position: 0)
end

private def discovery_topic(author : User, node : Node, title : String) : Topic
  CreateTopic.create!(user_id: author.id, node_id: node.id, title: title, content: "Body")
end

describe "Forum discovery" do
  it "shows the six newest visible topic IDs in lists and details without bumping old topics on replies or edits" do
    author = UserFactory.create
    node = discovery_node
    topics = Array.new(9) { |index| discovery_topic(author, node, "Topic #{index}") }
    section = CommentSectionQuery.new.topic_id(topics.first.id).first

    CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Recent reply to the oldest topic")
    UpdateTopic.update!(topics.first, title: "Edited oldest topic", actor_id: author.id)
    DeleteTopic.delete!(topics.last)

    expected = topics[1...-1].reverse.first(ForumAction::LATEST_TOPICS_LIMIT).map(&.id)

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      ["/forum", "/forum/#{topics.first.id}"].each do |path|
        response = client.get(path)
        document = XML.parse_html(response.body)
        card = document.xpath_node("//section[@id='forum-latest-topics']").not_nil!
        links = card.xpath_nodes(".//a")

        response.status_code.should eq(200)
        links.map { |link| URI.parse(link["href"]).path.split('/').last.to_i64 }.should eq(expected)
        links.each do |link|
          link["class"].should contain("truncate")
          link["title"].should eq(link.content)
          link["hx-target"].should eq("#forum-content")
        end
      end
    end
  end

  it "keeps the latest card global while preserving the selected node and filters in its links" do
    author = UserFactory.create
    reader = UserFactory.create
    node = discovery_node
    outside_node = discovery_node("outside")
    inside = discovery_topic(author, node, "Inside")
    outside = discovery_topic(author, outside_node, "Outside")
    SaveTopicFollow.create!(topic_id: inside.id, follower_id: reader.id)

    response = ApiClient.new.get("/forum?node=#{node.slug}&following=true&only_show_unread=true&only_show_unanswered=true&order_by=asc&backdoor_user_id=#{reader.id}")
    card = XML.parse_html(response.body).xpath_node("//section[@id='forum-latest-topics']").not_nil!
    links = card.xpath_nodes(".//a")

    links.map(&.content).should eq([outside.title, inside.title])
    links.each do |link|
      query = URI.parse(link["href"]).query_params
      query["node"].should eq(node.slug)
      query["following"].should eq("true")
      query["only_show_unread"].should eq("true")
      query["only_show_unanswered"].should eq("true")
      query["order_by"].should eq("asc")
    end
  end

  it "lets guests filter unanswered topics and updates the result when the last reply is removed" do
    author = UserFactory.create
    node = discovery_node
    unanswered = discovery_topic(author, node, "Unanswered")
    answered = discovery_topic(author, node, "Answered")
    section = CommentSectionQuery.new.topic_id(answered.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Answer")

    response = ApiClient.new.get("/forum?only_show_unanswered=true")
    document = XML.parse_html(response.body)
    list = document.xpath_node("//section[@id='forum-topics']").not_nil!

    response.status_code.should eq(200)
    list.xpath_nodes(".//h2/a").map(&.content).should eq([unanswered.title])
    document.xpath_node("//header[@id='forum-list-header']//input[@name='only_show_unanswered'][@checked]").should_not be_nil

    DeleteComment.delete!(comment)

    response = ApiClient.new.get("/forum?only_show_unanswered=true")
    list = XML.parse_html(response.body).xpath_node("//section[@id='forum-topics']").not_nil!
    list.xpath_nodes(".//h2/a").map(&.content).should contain(answered.title)
  end

  it "combines unanswered, node, follow and unread filters and preserves them through topic navigation" do
    author = UserFactory.create
    reader = UserFactory.create
    node = discovery_node
    other_node = discovery_node("other")
    match = discovery_topic(author, node, "Match")
    read = discovery_topic(author, node, "Already read")
    unfollowed = discovery_topic(author, node, "Not followed")
    outside = discovery_topic(author, other_node, "Other node")

    [match, read, outside].each { |topic| SaveTopicFollow.create!(topic_id: topic.id, follower_id: reader.id) }
    TopicReading.mark_as_read(topic_id: read.id, user_id: reader.id, last_reply_id: nil)

    path = "/forum?node=#{node.slug}&following=true&only_show_unread=true&only_show_unanswered=true&order_by=asc&backdoor_user_id=#{reader.id}"
    response = ApiClient.new.headers("HX-Request-Type": "partial").get(path)
    document = XML.parse_html(response.body)
    list = document.xpath_node("//section[@id='forum-topics']").not_nil!

    response.body.should_not contain("<!DOCTYPE")
    list.xpath_nodes(".//h2/a").map(&.content).should eq([match.title])
    list.content.should_not contain(unfollowed.title)
    link = list.xpath_node(".//h2/a").not_nil!
    URI.parse(link["href"]).query_params["only_show_unanswered"].should eq("true")
    URI.parse(link["href"]).query_params["order_by"].should eq("asc")

    response = ApiClient.new.get("#{link["href"]}&backdoor_user_id=#{reader.id}")
    document = XML.parse_html(response.body)
    document.xpath_node("//article/header/div/p/a").not_nil!["href"].should contain("only_show_unanswered=true")
    back = document.xpath_node("//button[contains(@script, 'go back')]").not_nil!
    back["script"].should contain("only_show_unanswered=true")
    back["script"].should contain("order_by=asc")
  end

  it "paginates unanswered results without including answered topics in the total" do
    author = UserFactory.create
    node = discovery_node
    unanswered = Array.new(App::DEFAULT_PER_PAGE + 1) { |index| discovery_topic(author, node, "Unanswered #{index}") }
    answered = discovery_topic(author, node, "Answered")
    section = CommentSectionQuery.new.topic_id(answered.id).first
    CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Answer")

    response = ApiClient.new.get("/forum?only_show_unanswered=true&page=2")
    document = XML.parse_html(response.body)
    list = document.xpath_node("//section[@id='forum-topics']").not_nil!

    response.status_code.should eq(200)
    list.xpath_nodes(".//h2/a").map(&.content).should eq([unanswered.first.title])
    list.xpath_nodes(".//a[contains(@href, 'page=1')]").each do |link|
      URI.parse(link["href"]).query_params["only_show_unanswered"].should eq("true")
    end
  end
end
