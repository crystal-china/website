require "../spec_helper"

describe "Admin comments" do
  around_each do |example|
    previous_email = User.super_admin_email
    User.super_admin_email = "comments-admin@example.com"

    example.run
  ensure
    if previous_email
      User.super_admin_email = previous_email
    end
  end

  it "requires sign-in and rejects non-administrators" do
    user = UserFactory.create
    response = ApiClient.new.get("/admin/comments")

    response.status_code.should eq(303)
    response.headers["Location"].should eq(SignIns::New.path)
    ApiClient.new.headers("HX-Request-Type": "partial").get("/admin/comments").status_code.should eq(401)
    ApiClient.new.get("/admin/comments?backdoor_user_id=#{user.id}").status_code.should eq(404)
  end

  it "shows translated previews, authors, sources and status without mutation controls" do
    admin = UserFactory.create &.email("comments-admin@example.com")
    author = UserFactory.create
    node = SaveNode.create!(name: "Sources", slug: "sources", summary: "Comments", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Comment source topic", content: "Body")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Root comment")
    long_content = "长" * 90
    reply = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: long_content)
    doc = DocContent.sync("/docs/index", File.read("public/markdowns/index.md"))
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    doc_comment = CreateComment.create!(user_id: author.id, comment_section_id: doc_thread.id, content: "Document comment")

    SetCommentWithdrawal.run!(comment_id: reply.id, actor: author, withdrawn: true)

    {
      "zh-CN" => {"正文", "作者", "所属主题／文档", "发布时间", "状态", "操作", "评论正文", "正常", "已撤回", "定位"},
      "en"    => {"Content", "Author", "Topic / document", "Published", "Status", "Actions", "Comment content", "Published", "Withdrawn", "Locate"},
    }.each do |locale, labels|
      response = ApiClient.new.get("/admin/comments?backdoor_user_id=#{admin.id}&locale=#{locale}")
      document = XML.parse_html(response.body)
      form = document.xpath_node("//main//form").not_nil!
      author_input = form.xpath_node(".//input[@name='login_name']").not_nil!
      sidebar_link = document.xpath_node("//main//aside//a[@href='/admin/comments']").not_nil!
      root_row = document.xpath_node("//tbody/tr[td/a[@href='/comments/#{root.id}']]").not_nil!
      reply_row = document.xpath_node("//tbody/tr[td/a[@href='/comments/#{reply.id}']]").not_nil!
      doc_row = document.xpath_node("//tbody/tr[td/a[@href='/comments/#{doc_comment.id}']]").not_nil!

      response.status_code.should eq(200)
      response.body.should contain("<!DOCTYPE")
      document.xpath_nodes("//thead/tr/th").map(&.content).should eq(labels[0..5].to_a)
      form["action"].should eq("/admin/comments")
      form["method"].should eq("get")
      form.xpath_node(".//input[@name='q']").not_nil!["placeholder"].should eq(labels[6])
      author_input["data-users-autocomplete-url"].should eq(Htmx::Users::Autocomplete.path)
      author_input.parent.not_nil!.xpath_node("./div[contains(@class, 'user-autocomplete-options')]").should_not be_nil
      sidebar_link["class"].should contain("bg-gray-900")
      root_row.xpath_node("./td[1]").not_nil!.content.should eq(root.content)
      root_row.xpath_node("./td[2]//a[@href='#{Users::Show.with(login_name: author.login_name).path}']").should_not be_nil
      root_row.xpath_node("./td[3]/a[@href='/forum/#{topic.id}']").not_nil!.content.should eq(topic.title)
      root_row.xpath_node("./td[4]/time").not_nil!["datetime"].should eq(root.created_at.to_rfc3339)
      root_row.xpath_node("./td[5]").not_nil!.content.should eq(labels[7])
      reply_row.xpath_node("./td[1]").not_nil!.content.should eq("#{long_content[0, 80]}...")
      reply_row.xpath_node("./td[5]").not_nil!.content.should eq(labels[8])
      doc_row.xpath_node("./td[3]/a[@href='#{doc.path_index}']").should_not be_nil
      document.xpath_nodes("//tbody/tr/td[last()]/a").each(&.content.should(eq(labels[9])))
      document.xpath_nodes("//tbody//button | //tbody//form | //tbody//*[@hx-delete or @hx-post or @hx-put or @hx-patch]").should be_empty
      reply.reload.content.should eq(long_content)
      reply.reload.withdrawn?.should be_true
    end
  end

  it "uses the existing location route for root comments, replies and document comments" do
    admin = UserFactory.create &.email("comments-admin@example.com")
    node = SaveNode.create!(name: "Location", slug: "location", summary: "Comments", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Location topic", content: "Body")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "Root")
    reply = ReplyToComment.create!(user_id: admin.id, parent_id: root.id, content: "Reply")
    doc = DocContent.sync("/docs/index", File.read("public/markdowns/index.md"))
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    doc_comment = CreateComment.create!(user_id: admin.id, comment_section_id: doc_thread.id, content: "Document comment")

    {root => "/forum/#{topic.id}", reply => "/forum/#{topic.id}", doc_comment => doc.path_index}.each do |comment, source|
      response = ApiClient.new.get("/comments/#{comment.id}?backdoor_user_id=#{admin.id}")

      response.status_code.should eq(303)
      response.headers["Location"].should eq("#{source}?comment_id=#{comment.id}")
    end
  end

  it "combines content and case-insensitive exact author filters across topics and documents" do
    admin = UserFactory.create &.email("comments-admin@example.com")
    author = UserFactory.create &.login_name("CommentAuthor")
    other_author = UserFactory.create
    node = SaveNode.create!(name: "Search", slug: "search", summary: "Comments", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Source", content: "Body")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    topic_comment = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Needle in a topic")
    doc = DocContent.sync("/docs/index", File.read("public/markdowns/index.md"))
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    doc_comment = CreateComment.create!(user_id: author.id, comment_section_id: doc_thread.id, content: "NEEDLE in a document")
    wrong_author = CreateComment.create!(user_id: other_author.id, comment_section_id: thread.id, content: "Needle by another author")
    wrong_keyword = CreateComment.create!(user_id: author.id, comment_section_id: thread.id, content: "Unrelated")
    response = ApiClient.new.get("/admin/comments?q=%20needle%20&login_name=%20COMMENTAUTHOR%20&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_nodes("//tbody/tr/td[last()]/a").map(&.["href"]).should eq([doc_comment, topic_comment].map { |comment| Comments::Show.with(id: comment.id).path })
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("needle")
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq("COMMENTAUTHOR")

    {
      "q=needle"                 => [wrong_author, doc_comment, topic_comment],
      "login_name=commentauthor" => [wrong_keyword, doc_comment, topic_comment],
    }.each do |filters, expected|
      response = ApiClient.new.get("/admin/comments?#{filters}&backdoor_user_id=#{admin.id}")
      paths = XML.parse_html(response.body).xpath_nodes("//tbody/tr/td[last()]/a").map(&.["href"])

      response.status_code.should eq(200)
      paths.should eq(expected.map { |comment| Comments::Show.with(id: comment.id).path })
    end
  end

  it "excludes deleted comments, deleted branches and comments on inaccessible topics or documents" do
    admin = UserFactory.create &.email("comments-admin@example.com")
    node = SaveNode.create!(name: "Visibility", slug: "visibility", summary: "Comments", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Visible source", content: "Body")
    thread = CommentSectionQuery.new.topic_id(topic.id).first
    visible = CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "Visible")
    deleted = CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "Deleted")
    deleted_root = CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "Deleted root")
    deleted_reply = ReplyToComment.create!(user_id: admin.id, parent_id: deleted_root.id, content: "Deleted reply")
    deleted_topic = CreateTopic.create!(user_id: admin.id, node_id: node.id, title: "Deleted source", content: "Body")
    deleted_thread = CommentSectionQuery.new.topic_id(deleted_topic.id).first
    topic_comment = CreateComment.create!(user_id: admin.id, comment_section_id: deleted_thread.id, content: "Hidden with topic")
    doc = DocContent.sync("/docs/index", File.read("public/markdowns/index.md"))
    doc_thread = CommentSectionQuery.new.doc_id(doc.id).first
    doc_comment = CreateComment.create!(user_id: admin.id, comment_section_id: doc_thread.id, content: "Hidden with document")

    DeleteComment.delete!(deleted)
    DeleteComment.delete!(deleted_root, delete_descendants: true)
    DeleteTopic.delete!(deleted_topic)
    SaveDoc.update!(doc, content: nil)

    response = ApiClient.new.get("/admin/comments?backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_nodes("//tbody/tr/td[last()]/a").map(&.["href"]).should eq([Comments::Show.with(id: visible.id).path])

    {deleted, deleted_root, deleted_reply, topic_comment, doc_comment}.each do |comment|
      ApiClient.new.get("/comments/#{comment.id}?backdoor_user_id=#{admin.id}").status_code.should eq(404)
    end
  end

  it "escapes preview HTML and treats LIKE wildcard characters and backslashes as literal search text" do
    admin = UserFactory.create &.email("comments-admin@example.com")
    doc = DocContent.sync("/docs/index", File.read("public/markdowns/index.md"))
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    literal = CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "<script>alert(1)</script> 100%_ back\\slash")

    CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "100XA backslash")

    AppDatabase.transaction do
      AppDatabase.exec "SET LOCAL enable_seqscan = off"

      {"%", "_", "\\", "CrIpT"}.each do |keyword|
        response = ApiClient.new.get("/admin/comments?q=#{URI.encode_www_form(keyword)}&backdoor_user_id=#{admin.id}")
        document = XML.parse_html(response.body)

        response.status_code.should eq(200)
        document.xpath_nodes("//tbody/tr/td[last()]/a").map(&.["href"]).should eq([Comments::Show.with(id: literal.id).path]), "Literal search: #{keyword.inspect}"
        document.xpath_node("//tbody/tr/td[1]").not_nil!.content.should eq(literal.content)
        document.xpath_node("//tbody//script").should be_nil
      end
    end
  end

  it "paginates newest comments first and preserves keyword and author filters" do
    admin = UserFactory.create &.email("comments-admin@example.com")
    doc = DocContent.sync("/docs/index", File.read("public/markdowns/index.md"))
    thread = CommentSectionQuery.new.doc_id(doc.id).first
    comments = Array.new(App::DEFAULT_PER_PAGE + 1) do |index|
      CreateComment.create!(user_id: admin.id, comment_section_id: thread.id, content: "Paged comment #{index}")
    end
    response = ApiClient.new.get("/admin/comments?q=Paged%20comment&login_name=#{admin.login_name}&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)
    paths = document.xpath_nodes("//tbody/tr/td[last()]/a").map(&.["href"])
    next_path = document.xpath_node("//main//nav/a[contains(@href, 'page=2')]").not_nil!["href"]
    filters = URI.parse(next_path).query_params

    response.status_code.should eq(200)
    paths.should eq(comments.reverse.first(App::DEFAULT_PER_PAGE).map { |comment| Comments::Show.with(id: comment.id).path })
    filters["q"].should eq("Paged comment")
    filters["login_name"].should eq(admin.login_name)
    document.xpath_node("//form//input[@name='page']").should be_nil

    response = ApiClient.new.get(next_path)
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    response.body.should contain("<!DOCTYPE")
    document.xpath_nodes("//tbody/tr/td[last()]/a").map(&.["href"]).should eq([Comments::Show.with(id: comments.first.id).path])
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("Paged comment")
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq(admin.login_name)
  end

  it "shows an empty state without removing the search form" do
    admin = UserFactory.create &.email("comments-admin@example.com")

    {"q=missing-comment", "login_name=missing-user"}.each do |filters|
      response = ApiClient.new.get("/admin/comments?#{filters}&backdoor_user_id=#{admin.id}&locale=en")
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node("//main").not_nil!.content.should contain("No matching comments.")
      document.xpath_node("//table").should be_nil
      document.xpath_node("//main//form").should_not be_nil
    end
  end
end
