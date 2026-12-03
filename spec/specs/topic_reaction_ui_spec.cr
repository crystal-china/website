require "../spec_helper"

private def topic_for_reaction_ui(*, author : User) : Topic
  node = SaveNode.create!(name: "Reaction UI", slug: "reaction-ui", summary: "Reactions", color: "#16a34a", position: 0)

  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Topic reaction UI", content: "Topic body")
end

describe "Topic reactions" do
  it "renders reaction counts, viewer-specific selections, and a read-only score on full and partial pages" do
    author = UserFactory.create
    reader = UserFactory.create
    topic = topic_for_reaction_ui(author: author)
    ToggleReaction.run!(topic_id: topic.id, user_id: author.id, reaction_type: "❤️")
    ToggleReaction.run!(topic_id: topic.id, user_id: author.id, reaction_type: "👍")
    ToggleReaction.run!(topic_id: topic.id, user_id: reader.id, reaction_type: "👎")
    ToggleReaction.run!(topic_id: topic.id, user_id: UserFactory.create.id, reaction_type: "👍")

    {ApiClient.new, ApiClient.new.headers("HX-Request-Type": "partial")}.each do |client|
      {nil, author, reader}.each do |viewer|
        path = "/forum/#{topic.id}"
        path += "?backdoor_user_id=#{viewer.id}" if viewer
        response = client.get(path)
        document = XML.parse_html(response.body)
        reactions = document.xpath_node("//div[@id='topic-#{topic.id}-reactions']").not_nil!
        buttons = reactions.xpath_nodes("./button")
        score_card = document.xpath_node("//div[@id='topic-#{topic.id}-score']").not_nil!

        response.status_code.should eq(200)
        buttons.size.should eq(7)
        buttons.first.xpath_node("./span[1]").not_nil!.content.should eq("❤️")
        buttons.first.xpath_node("./span[2]").not_nil!.content.should eq("1")
        score_card.xpath_nodes("./span").size.should eq(1)
        score_card.xpath_node("./span[1]").not_nil!.content.should eq("2")
        score_card.xpath_node("./img").not_nil!["src"].should eq(Lucky::AssetHelpers.asset("svgs/star.svg"))
        score_card.xpath_node("./img").not_nil!["class"].split.should contain("opacity-100")
        score_card.xpath_node("./span[1]").not_nil!["class"].split.should contain("text-black")
        score_card.xpath_node("./img").not_nil!["alt"].should eq("得分")
        score_card["title"].should eq("得分 = 👍 + ❤️ − 👎")
        score_card["class"].split.should_not contain("flex-row-reverse")
        score_card.xpath_node(".//button | .//*[@hx-patch]").should be_nil
        score_card["hx-patch"]?.should be_nil

        if viewer
          buttons.each do |button|
            values = JSON.parse(button["hx-vals"])
            values["topic_id"].as_i64.should eq(topic.id)
            values.as_h.has_key?("doc_id").should be_false
            values.as_h.has_key?("comment_id").should be_false
            button["hx-patch"].should eq("/htmx/reaction")
            button["hx-swap"].should eq("none")
            button["hx-sync"].should eq("#topic-#{topic.id}-reactions:drop")
            button["hx-disable"].should eq("#topic-#{topic.id}-reactions button")
          end
          selected_types = buttons.select(&.["class"].includes?("reaction-button-selected")).map do |button|
            JSON.parse(button["hx-vals"])["reaction_type"].as_s
          end
          selected_types.sort.should eq(viewer == author ? ["👍", "❤️"].sort : ["👎"])
        else
          reactions.xpath_node(".//*[@hx-patch]").should be_nil
        end
      end
    end
  end

  it "synchronizes reaction buttons and score without replacing topic content or comments" do
    author = UserFactory.create
    reader = UserFactory.create
    topic = topic_for_reaction_ui(author: author)
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    path = "/htmx/reaction?backdoor_user_id=#{reader.id}"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      [
        {"❤️", ["❤️"], 1, "text-black", "opacity-100"},
        {"👍", ["❤️", "👍"], 2, "text-black", "opacity-100"},
        {"👎", ["👎"], -1, "text-red-700", "opacity-100"},
        {"❤️", ["❤️"], 1, "text-black", "opacity-100"},
        {"❤️", [] of String, 0, "text-gray-500", "opacity-40"},
      ].each do |reaction_type, expected_types, expected_score, expected_color, expected_opacity|
        response = client.patch(path, topic_id: topic.id, reaction_type: reaction_type)
        document = XML.parse_html(response.body)
        reaction_partial = document.xpath_node("//hx-partial[@hx-target='closest div']").not_nil!
        score_partial = document.xpath_node("//hx-partial[@hx-target='#topic-#{topic.id}-score']").not_nil!
        score_card = score_partial.xpath_node("./div").not_nil!

        response.status_code.should eq(200)
        document.xpath_nodes("//hx-partial").size.should eq(2)
        document.xpath_node("//article | //head | //section[@id='form_with_comments']").should be_nil
        reaction_partial["hx-swap"].should eq("innerHTML show:none")
        score_partial["hx-swap"].should eq("outerHTML show:none")
        reaction_partial.xpath_nodes("./button").each do |button|
          type = JSON.parse(button["hx-vals"])["reaction_type"].as_s
          button.xpath_node("./span[2]").not_nil!.content.should eq(expected_types.count(type).to_s)
          button["class"].includes?("reaction-button-selected").should eq(expected_types.includes?(type))
          button["hx-swap"].should eq("none")
          button["hx-sync"].should eq("#topic-#{topic.id}-reactions:drop")
          button["hx-disable"].should eq("#topic-#{topic.id}-reactions button")
        end
        score_card["id"].should eq("topic-#{topic.id}-score")
        score_card.xpath_node("./span[1]").not_nil!.content.should eq(expected_score.to_s)
        score_card.xpath_node("./img").not_nil!["src"].should eq(Lucky::AssetHelpers.asset("svgs/star.svg"))
        score_card.xpath_node("./img").not_nil!["class"].split.should contain(expected_opacity)
        score_card.xpath_node("./span[1]").not_nil!["class"].split.should contain(expected_color)
        score_card.xpath_node(".//button | .//*[@hx-patch]").should be_nil
        topic.reload.score.should eq(expected_score)
        ReactionQuery.new.topic_id(topic.id).user_id(reader.id).map(&.reaction_type).sort.should eq(expected_types.sort)
      end
    end
  end

  it "updates comment and document reaction buttons without rendering a topic score" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/shared-reaction-response", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Comment")
    client = ApiClient.new.headers("HX-Request-Type": "partial")

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      [{"comment_id", comment.id, 7}, {"doc_id", doc.id, 3}].each do |key, id, button_count|
        path = "/htmx/reaction?#{key}=#{id}&backdoor_user_id=#{author.id}"

        [
          {"👍", "👍", 1, "text-black", "opacity-100"},
          {"👍", nil, 0, "text-gray-500", "opacity-40"},
          {"👎", "👎", -1, "text-red-700", "opacity-100"},
        ].each do |reaction_type, selected_type, expected_score, expected_color, expected_opacity|
          response = client.patch(path, reaction_type: reaction_type)
          document = XML.parse_html(response.body)
          partial = document.xpath_node("//hx-partial[@hx-target='closest div']").not_nil!
          buttons = partial.xpath_nodes("./button")

          response.status_code.should eq(200)
          partial.xpath_node("./div[contains(@id, '-score')]").should be_nil
          document.xpath_nodes("//hx-partial").size.should eq(2)
          score_id = key == "comment_id" ? "comment-#{id}-score" : "doc-#{id}-score"
          score_partial = document.xpath_node("//hx-partial[@hx-target='##{score_id}']").not_nil!
          score_card = score_partial.xpath_node("./div[@id='#{score_id}']").not_nil!

          score_partial["hx-swap"].should eq("outerHTML show:none")
          score_card.xpath_node("./span").not_nil!.content.should eq(expected_score.to_s)
          score_card.xpath_node("./span").not_nil!["class"].split.should contain(expected_color)
          score_card.xpath_node("./img").not_nil!["src"].should eq(Lucky::AssetHelpers.asset("svgs/star.svg"))
          score_card.xpath_node("./img").not_nil!["class"].split.should contain(expected_opacity)
          score_card.xpath_node(".//button | .//*[@hx-patch]").should be_nil
          score_card["title"].should eq("得分 = 👍 + ❤️ − 👎")

          score_card.xpath_node("./img").not_nil!["class"].split.should contain("h-5")
          score_card.xpath_node("./span").not_nil!["class"].split.should contain("w-[4ch]")
          score_card.xpath_node("./span").not_nil!["class"].split.should contain("text-left")
          score_card["class"].split.should contain("bg-transparent")
          score_card["class"].split.should_not contain("flex-row-reverse")
          score_card.xpath_nodes("./*").map(&.name).should eq(["img", "span"])
          document.xpath_node("//*[starts-with(@id, 'topic-')][contains(@id, '-score')]").should be_nil
          partial["hx-swap"].should eq("innerHTML show:none")
          buttons.size.should eq(button_count)
          buttons.each do |button|
            values = JSON.parse(button["hx-vals"])
            type = values["reaction_type"].as_s
            count = type == selected_type ? 1 : 0

            values[key].as_i64.should eq(id)
            values.as_h.has_key?("topic_id").should be_false
            button["hx-patch"].should eq("/htmx/reaction")
            button.xpath_node("./span[2]").not_nil!.content.should eq(count.to_s)
            button["class"].includes?("reaction-button-selected").should eq(count == 1)
          end
        end
      end
    end
  end

  it "renders compact scores for roots and replies before any reaction request" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/comment-score-ui", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Root")
    reply = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "Long reply " * 30)
    zero_reply = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "Zero score")
    ToggleReaction.run!(comment_id: root.id, user_id: author.id, reaction_type: "👎")
    ToggleReaction.run!(comment_id: reply.id, user_id: author.id, reaction_type: "❤️")

    {nil, author}.each do |viewer|
      {
        "comment_section_id=#{section.id}" => [{root, -1, "text-red-700", "opacity-100"}],
        "root_id=#{root.id}"               => [{reply, 1, "text-black", "opacity-100"}, {zero_reply, 0, "text-gray-500", "opacity-40"}],
      }.each do |target, expected|
        path = "/htmx/comments?#{target}"
        path += "&backdoor_user_id=#{viewer.id}" if viewer
        response = ApiClient.new.get(path)
        document = XML.parse_html(response.body)

        response.status_code.should eq(200)
        expected.each do |comment, score, color, opacity|
          score_card = document.xpath_node("//article[@id='comment-#{comment.id}']//header//div[@id='comment-#{comment.id}-score']").not_nil!

          document.xpath_nodes("//div[@id='comment-#{comment.id}-score']").size.should eq(1)
          document.xpath_node("//footer[@id='comment-#{comment.id}-footer']//div[@id='comment-#{comment.id}-score']").should be_nil
          score_card["class"].split.should contain("bg-transparent")
          score_card["class"].split.should_not contain("flex-row-reverse")
          score_card.xpath_nodes("./*").map(&.name).should eq(["img", "span"])
          score_card.xpath_node("./span").not_nil!["class"].split.should contain("w-[4ch]")
          score_card.xpath_node("./span").not_nil!["class"].split.should contain("text-left")
          score_card.xpath_node("./span").not_nil!.content.should eq(score.to_s)
          score_card.xpath_node("./span").not_nil!["class"].split.should contain(color)
          score_card.xpath_node("./img").not_nil!["class"].split.should contain(opacity)
          score_card.xpath_node("./img").not_nil!["src"].should eq(Lucky::AssetHelpers.asset("svgs/star.svg"))
          score_card.xpath_node(".//button | .//*[@hx-patch]").should be_nil
        end
      end
    end
  end

  it "rejects invalid and unavailable targets before rendering a topic reaction response" do
    author = UserFactory.create
    topic = topic_for_reaction_ui(author: author)
    doc = SaveDoc.create!(path_index: "/docs/topic-reaction-ui", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Comment")
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    path = "/htmx/reaction?backdoor_user_id=#{author.id}"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      client.patch(path, topic_id: topic.id, comment_id: comment.id, reaction_type: "❤️").status_code.should eq(400)
      client.patch(path, topic_id: topic.id, doc_id: doc.id, reaction_type: "❤️").status_code.should eq(400)
      client.patch(path, topic_id: topic.id, comment_id: comment.id, doc_id: doc.id, reaction_type: "❤️").status_code.should eq(400)
      client.patch(path, topic_id: topic.id, reaction_type: "invalid").status_code.should eq(400)
      client.patch(path, topic_id: 0, reaction_type: "❤️").status_code.should eq(404)
      ApiClient.new.headers("HX-Request-Type": "partial").patch("/htmx/reaction", topic_id: topic.id, reaction_type: "❤️").status_code.should eq(401)
      DeleteTopic.delete!(topic)
      client.patch(path, topic_id: topic.id, reaction_type: "❤️").status_code.should eq(404)
    end

    ReactionQuery.new.any?.should be_false
  end
end
