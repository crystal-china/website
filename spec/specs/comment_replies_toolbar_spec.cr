require "../spec_helper"

describe "Comment replies toolbar" do
  it "keeps the toggle, count, and sort together without changing the main toolbar or load-more responses" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/replies-toolbar", content: "正文")
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "root")
    replies = Array.new(12) do |index|
      ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "reply #{index}")
    end

    response = ApiClient.new.get("/htmx/comments?comment_section_id=#{thread.id}")
    document = XML.parse_html(response.body)
    toggle = document.xpath_node("//div[@id='comment-#{root.id}-replies-toggle']").not_nil!
    expand = toggle.xpath_node("./button[not(@hidden)]").not_nil!

    response.status_code.should eq(200)
    toggle.xpath_node("./input[@id='comment-#{root.id}-replies-order-by']").not_nil!["value"].should eq("desc")
    expand.content.should contain("共 12 条回复")
    expand["hx-target"].should eq("#comment-#{root.id}-replies")
    toggle.xpath_node(".//a").should be_nil
    document.xpath_nodes("//a[@hx-target='#comments']").size.should eq(3)
    document.xpath_node("//*[@id='comments-count']").not_nil!.content.should eq("共 1 条回复")

    response = ApiClient.new.get(expand["hx-get"])
    document = XML.parse_html(response.body)
    toggle = document.xpath_node("//div[@id='comment-#{root.id}-replies-toggle']").not_nil!
    sort_links = toggle.xpath_nodes(".//a")
    collapse = toggle.xpath_node("./button[not(@hidden)]").not_nil!

    response.status_code.should eq(200)
    document.xpath_node("//div[@id='comment-#{root.id}-replies']").should_not be_nil
    document.xpath_node("//div[@id='comment-#{root.id}-body']").should be_nil
    document.xpath_node("//*[@id='comment-#{root.id}-replies-list-count']").should be_nil
    collapse.content.should eq("共 12 条回复")
    collapse["script"].should contain("add @hidden to #comment-#{root.id}-replies-sort")
    sort_links.map { |link| link["hx-target"] }.should eq(Array.new(3, "#comment-#{root.id}-replies"))

    oldest_link = sort_links.find { |link| URI.parse(link["hx-get"]).query_params["order_by"]? == "asc" }.not_nil!
    response = ApiClient.new.get(oldest_link["hx-get"])
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//div[@id='comment-#{root.id}-replies-toggle']/input").not_nil!["value"].should eq("asc")
    document.xpath_node("//div[@id='comment-#{root.id}-replies-sort']//a[contains(@class, 'segmented-option-active')]").not_nil!.content.should eq("最早")
    document.xpath_nodes("//article").map(&.["id"]).should eq(replies.first(10).map { |reply| "comment-#{reply.id}" })

    load_more = document.xpath_node("//button[@hx-target='closest div'][@hx-get]").not_nil!
    response = ApiClient.new.get(load_more["hx-get"])
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//div[@id='comment-#{root.id}-replies-toggle']").should be_nil
    document.xpath_nodes("//article").map(&.["id"]).should eq(replies.last(2).map { |reply| "comment-#{reply.id}" })
  end

  it "uses the current reply-list order when replying through an unchanged root button or a child button" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/reply-sort-submission", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Root")
    replies = Array.new(App::SMALL_PER_PAGE + 2) do |index|
      reply = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "Reply #{index}")
      counts = reply.reaction_counts
      counts.👍 = index % 3
      UpdateCommentReactionCounts.update!(reply, reaction_counts: counts)
    end
    client = ApiClient.new
    response = client.get("/htmx/comments?comment_section_id=#{section.id}&backdoor_user_id=#{author.id}")
    main_document = XML.parse_html(response.body)
    root_button = main_document.xpath_node("//div[@id='comment-#{root.id}-controls']//button[@data-comment-reply]").not_nil!

    main_document.xpath_node("//input[@id='comments-order-by']").not_nil!["value"].should eq("desc")
    URI.parse(root_button["hx-get"]).query_params["order_by"]?.should be_nil

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      {"asc" => "最早", "score" => "高赞"}.each do |order, label|
        response = client.get("/htmx/comments?root_id=#{root.id}&order_by=#{order}&backdoor_user_id=#{author.id}")
        reply_document = XML.parse_html(response.body)
        child_button = reply_document.xpath_node("//div[@id='comment-#{root.id}-replies-list']/article[1]//button[@data-comment-reply]").not_nil!

        # 根评论按钮没有重绘；请求使用更新后的子回复区隐藏输入。
        {root_button, child_button}.each_with_index do |button, index|
          button["hx-include"].should eq("#comment-#{root.id}-replies-order-by")
          sort_input = reply_document.xpath_node("//*[@id='#{button["hx-include"].lchop("#")}']").not_nil!
          sort_input["value"].should eq(order)
          path = URI.parse(button["hx-get"])
          query = path.query_params
          query[sort_input["name"]] = sort_input["value"]
          query["backdoor_user_id"] = author.id.to_s
          path.query = query.to_s
          response = client.get(path.to_s)
          form = XML.parse_html(response.body).xpath_node("//form[@id='comment-form']").not_nil!
          form_order = form.xpath_node(".//input[@name='order_by']").not_nil!["value"]

          response.status_code.should eq(200)
          form_order.should eq(order)
          form["hx-target"].should eq("#comment-#{root.id}-replies")

          content = "Posted from #{order} #{index}"
          response = client.post(
            "#{form["hx-post"]}?backdoor_user_id=#{author.id}",
            content: content,
            order_by: form_order
          )
          created = CommentQuery.new.comment_section_id(section.id).content(content).first
          replies << created
          document = XML.parse_html(response.body)
          expected = order == "asc" ? replies.sort_by(&.floor) : replies.sort_by { |reply| {-reply.score, -reply.id} }

          response.status_code.should eq(200)
          created.root_id.should eq(root.id)
          document.xpath_node("//input[@id='comment-#{root.id}-replies-order-by']").not_nil!["value"].should eq(order)
          document.xpath_node("//a[contains(@class, 'segmented-option-active')]").not_nil!.content.should eq(label)
          document.xpath_nodes("//article").map(&.["id"]).should eq(expected.first(App::SMALL_PER_PAGE).map { |reply| "comment-#{reply.id}" })
        end
      end
    end
  end

  it "keeps the reply-list order available before the first child reply exists" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/first-reply-order", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Root")
    response = ApiClient.new.get("/htmx/comments?comment_section_id=#{section.id}&order_by=asc&backdoor_user_id=#{author.id}")
    document = XML.parse_html(response.body)
    toolbar = document.xpath_node("//div[@id='comment-#{root.id}-replies-toggle'][@class='hidden']").not_nil!
    button = document.xpath_node("//div[@id='comment-#{root.id}-controls']//button[@data-comment-reply]").not_nil!

    response.status_code.should eq(200)
    toolbar.xpath_node("./input[@id='comment-#{root.id}-replies-order-by']").not_nil!["value"].should eq("asc")
    button["hx-include"].should eq("#comment-#{root.id}-replies-order-by")
    URI.parse(button["hx-get"]).query_params["order_by"]?.should be_nil
  end
end
