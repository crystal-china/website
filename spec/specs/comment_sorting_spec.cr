require "../spec_helper"

private def comments_with_scores(*, author : User, section : CommentSection, root : Comment? = nil) : Array(Comment)
  scores = [5, 2] + Array.new(App::SMALL_PER_PAGE, 0) + [-1]

  scores.map do |score|
    comment = if root
                ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "Reply with score #{score}")
              else
                CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Root with score #{score}")
              end
    counts = comment.reaction_counts

    if score >= 0
      counts.👍 = score
    else
      counts.👎 = -score
    end

    UpdateCommentReactionCounts.update!(comment, reaction_counts: counts)
  end
end

describe "Comment sorting" do
  it "sorts roots and replies by score, keeps existing time orders, and preserves sorting when loading more" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/comment-sorting", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    roots = comments_with_scores(author: author, section: section)
    root = roots[2]
    replies = comments_with_scores(author: author, section: section, root: root)
    client = ApiClient.new

    {"comment_section_id=#{section.id}" => roots, "root_id=#{root.id}" => replies}.each do |target, comments|
      {
        "asc"   => comments,
        "desc"  => comments.reverse,
        "score" => comments.sort_by { |comment| {-comment.score, -comment.id} },
      }.each do |order, expected|
        response = client.get("/htmx/comments?#{target}&order_by=#{order}")
        document = XML.parse_html(response.body)

        response.status_code.should eq(200)
        document.xpath_nodes("//article").map(&.["id"]).should eq(expected.first(App::SMALL_PER_PAGE).map { |comment| "comment-#{comment.id}" })
        document.xpath_nodes("//a[contains(@href, 'order_by=')]").map(&.content).should eq(["最新", "高赞", "最早"])
        document.xpath_node("//input[@name='order_by']").not_nil!["value"].should eq(order)

        if order == "score"
          document.xpath_node("//a[contains(@class, 'segmented-option-active')]").not_nil!.content.should eq("高赞")
        end

        load_more = document.xpath_node("//button[@hx-target='closest div'][@hx-get]").not_nil!
        load_more["hx-get"].should contain("order_by=#{order}")
        response = client.get(load_more["hx-get"])
        document = XML.parse_html(response.body)

        response.status_code.should eq(200)
        document.xpath_nodes("//article").map(&.["id"]).should eq(expected.skip(App::SMALL_PER_PAGE).map { |comment| "comment-#{comment.id}" })
      end
    end
  end
end
