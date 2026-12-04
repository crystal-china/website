require "../spec_helper"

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
  it "highlights only the saved root comment or reply without showing success text" do
    author = UserFactory.create
    doc = DocContent.sync("/docs/comment-success", "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    client = ApiClient.new

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      {"zh-CN", "en"}.each do |locale|
        response = client.post(
          "/htmx/comments?backdoor_user_id=#{author.id}&locale=#{locale}",
          comment_section_id: section.id,
          content: "Root #{locale}"
        )
        root = CommentQuery.new.comment_section_id(section.id).content("Root #{locale}").first

        expect_comment_save_highlight(response: response, comment_id: root.id)

        response = client.post(
          "/htmx/comments/#{root.id}/replies?backdoor_user_id=#{author.id}&locale=#{locale}",
          content: "Reply #{locale}"
        )
        reply = CommentQuery.new.parent_id(root.id).first

        expect_comment_save_highlight(response: response, comment_id: reply.id)

        {root, reply}.each do |comment|
          response = client.post(
            "/htmx/comments/#{comment.id}?backdoor_user_id=#{author.id}&locale=#{locale}",
            content: "Edited #{comment.content}"
          )

          expect_comment_save_highlight(response: response, comment_id: comment.id)
        end

        response = client.get("/htmx/comments?comment_section_id=#{section.id}&backdoor_user_id=#{author.id}&locale=#{locale}")
        response.status_code.should eq(200)
        XML.parse_html(response.body).xpath_nodes("//output").should be_empty
        XML.parse_html(response.body).xpath_nodes("//div[contains(@id, '-content')][@script]").should be_empty

        response = client.get("/htmx/comments?root_id=#{root.id}&backdoor_user_id=#{author.id}&locale=#{locale}")
        response.status_code.should eq(200)
        XML.parse_html(response.body).xpath_nodes("//output").should be_empty
        XML.parse_html(response.body).xpath_nodes("//div[contains(@id, '-content')][@script]").should be_empty
      end
    end
  end
end
