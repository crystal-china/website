require "../spec_helper"

describe "Quoting selected comment text" do
  it "marks root and nested comment bodies without adding a permanent quote button" do
    author = UserFactory.create
    node = SaveNode.create!(name: "Quotes", slug: "quotes", summary: "Quotes", color: "#0284c7", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Quotes", content: "Body")
    section = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Root")
    child = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "First paragraph\n\n**Second paragraph**")

    {
      {"/htmx/comments?comment_section_id=#{section.id}", root},
      {"/htmx/comments?root_id=#{root.id}&order_by=asc", child},
    }.each do |path, comment|
      response = ApiClient.new.get("#{path}&backdoor_user_id=#{author.id}")
      document = XML.parse_html(response.body)
      body = document.xpath_node("//*[@data-quote-comment-id='#{comment.id}']").not_nil!
      reply = document.xpath_node("//*[@id='comment-#{comment.id}-controls']//button[@data-comment-reply]").not_nil!

      response.status_code.should eq(200)
      body["data-quote-source"].should eq(Comments::Show.with(id: comment.id).path)
      body.content.should_not contain(author.nickname)
      reply["hx-get"].should eq(Htmx::Comments::New.with(id: comment.id).path)
      reply["hx-include"].should eq("#comment-#{root.id}-replies-order-by")
      document.xpath_nodes("//button[contains(@hx-get, 'quote=true')]").should be_empty
      response.body.should_not contain("svgs/comments/quote.svg")
    end

    response = ApiClient.new.get("/htmx/comments/new?id=#{child.id}&order_by=asc&backdoor_user_id=#{author.id}")
    document = XML.parse_html(response.body)
    form = document.xpath_node("//form[@id='comment-form']").not_nil!

    form["action"].should eq("/htmx/comments/#{child.id}/replies")
    form["hx-target"].should eq("#comment-#{root.id}-replies")
    form["data-draft-key"].should eq("#{author.id}:reply:#{child.id}")
    form.xpath_node(".//textarea[@name='content']").not_nil!.content.should eq("")
    form.xpath_node(".//input[@name='order_by']").not_nil!["value"].should eq("asc")
  end

  it "also marks document comment bodies and retains normal reply authorization" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/quotes", content: "Doc")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Quote part of this")

    response = ApiClient.new.get("/htmx/comments?comment_section_id=#{section.id}&backdoor_user_id=#{author.id}")
    document = XML.parse_html(response.body)
    document.xpath_node("//*[@data-quote-comment-id='#{comment.id}']").not_nil!["data-quote-source"].should eq(Comments::Show.with(id: comment.id).path)

    ApiClient.new.get("/htmx/comments/new?id=#{comment.id}").status_code.should eq(401)
    DeleteComment.delete!(comment)
    ApiClient.new.get("/htmx/comments/new?id=#{comment.id}&backdoor_user_id=#{author.id}").status_code.should eq(404)
  end
end
