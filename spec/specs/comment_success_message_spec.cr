require "../spec_helper"

private def expect_comment_success_flash(*, response, message : String) : Nil
  document = XML.parse_html(response.body)
  partial = document.xpath_node("//hx-partial[@hx-target='#page-flash']").not_nil!
  notice = partial.xpath_node(".//*[@flow-id='flash']").not_nil!

  partial["hx-swap"].should eq("innerHTML show:none")
  notice.content.should eq(message)
  notice["class"].should contain("flash-message--success")
  notice["script"].should contain("wait 15s")
end

private def expect_comment_save_highlight(*, response, comment_id : Int64) : Nil
  response.status_code.should eq(200)
  document = XML.parse_html(response.body)
  highlighted = document.xpath_nodes("//div[contains(@id, '-content')][@script]")

  highlighted.map(&.["id"]).should eq(["comment-#{comment_id}-content"])
  script = highlighted.first["script"]
  script.should contain("set card to the closest <article/>")
  script.should contain("add .comment-focused to card")
  script.should contain("wait 2s")
  script.should contain("remove .comment-focused from card")
  script.should_not contain("scroll")
  document.xpath_nodes("//output").should be_empty
end

describe "Comment save feedback" do
  it "shows a global success message and highlights only the saved root comment or reply" do
    author = UserFactory.create
    doc = DocContent.sync("/docs/comment-success", "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    client = ApiClient.new

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      {"zh-CN" => {"发表成功", "更新成功"}, "en" => {"Posted successfully", "Updated successfully"}}.each do |locale, labels|
        response = client.post(
          "/htmx/comments?backdoor_user_id=#{author.id}&locale=#{locale}",
          comment_section_id: section.id,
          content: "Root #{locale}"
        )
        root = CommentQuery.new.comment_section_id(section.id).content("Root #{locale}").first

        expect_comment_save_highlight(response: response, comment_id: root.id)
        expect_comment_success_flash(response: response, message: labels[0])

        response = client.post(
          "/htmx/comments/#{root.id}/replies?backdoor_user_id=#{author.id}&locale=#{locale}",
          content: "Reply #{locale}"
        )
        reply = CommentQuery.new.parent_id(root.id).first

        expect_comment_save_highlight(response: response, comment_id: reply.id)
        expect_comment_success_flash(response: response, message: labels[0])

        {root, reply}.each do |comment|
          response = client.post(
            "/htmx/comments/#{comment.id}?backdoor_user_id=#{author.id}&locale=#{locale}",
            content: "Edited #{comment.content}"
          )

          expect_comment_save_highlight(response: response, comment_id: comment.id)
          expect_comment_success_flash(response: response, message: labels[1])
        end

        response = client.get("/htmx/comments?comment_section_id=#{section.id}&backdoor_user_id=#{author.id}&locale=#{locale}")
        response.status_code.should eq(200)
        XML.parse_html(response.body).xpath_nodes("//output").should be_empty
        XML.parse_html(response.body).xpath_nodes("//div[contains(@id, '-content')][@script]").should be_empty
        XML.parse_html(response.body).xpath_node("//hx-partial[@hx-target='#page-flash']").should be_nil

        response = client.get("/htmx/comments?root_id=#{root.id}&backdoor_user_id=#{author.id}&locale=#{locale}")
        response.status_code.should eq(200)
        XML.parse_html(response.body).xpath_nodes("//output").should be_empty
        XML.parse_html(response.body).xpath_nodes("//div[contains(@id, '-content')][@script]").should be_empty
        XML.parse_html(response.body).xpath_node("//hx-partial[@hx-target='#page-flash']").should be_nil
      end
    end
  end

  it "reports posting success even when the new root comment or reply is outside the returned page" do
    author = UserFactory.create
    client = ApiClient.new

    {false, true}.each do |replying|
      doc = DocContent.sync("/docs/comment-success-#{replying}", "Document")
      section = CommentSectionQuery.new.doc_id(doc.id).first
      root = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Root") if replying
      existing = (App::SMALL_PER_PAGE + 1).times.map do |index|
        comment = if root
                    ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "Existing #{index}")
                  else
                    CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Existing #{index}")
                  end
        counts = comment.reaction_counts
        counts.👍 = 5
        UpdateCommentReactionCounts.update!(comment, reaction_counts: counts)
      end.to_a

      Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
        {"asc", "score"}.each do |order|
          content = "Outside page #{replying} #{order}"
          response = if root
                       client.post(
                         "/htmx/comments/#{root.id}/replies?backdoor_user_id=#{author.id}",
                         content: content,
                         order_by: order
                       )
                     else
                       client.post(
                         "/htmx/comments?backdoor_user_id=#{author.id}",
                         comment_section_id: section.id,
                         content: content,
                         order_by: order
                       )
                     end
          created = CommentQuery.new.comment_section_id(section.id).content(content).first
          document = XML.parse_html(response.body)
          expected = order == "asc" ? existing : existing.reverse

          response.status_code.should eq(200)
          response.headers["X-Draft-Saved"].should eq("true")
          expect_comment_success_flash(response: response, message: "发表成功")
          document.xpath_nodes("//article").map(&.["id"]).should eq(expected.first(App::SMALL_PER_PAGE).map { |comment| "comment-#{comment.id}" })
          document.xpath_node("//article[@id='comment-#{created.id}']").should be_nil
          document.xpath_node("//input[@name='order_by']").not_nil!["value"].should eq(order)
          document.xpath_nodes("//div[contains(@id, '-content')][@script]").should be_empty
        end

        path = root ? "/htmx/comments/#{root.id}/replies" : "/htmx/comments"
        response = client.post("#{path}?backdoor_user_id=#{author.id}", comment_section_id: section.id, content: " ")
        response.status_code.should eq(400)
        response.body.should_not contain("#page-flash")
      end
    end
  end
end
