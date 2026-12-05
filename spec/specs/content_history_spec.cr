require "timecop"
require "../spec_helper"
require "lucky_task"
require "../../tasks/db/fix/content_revisions"

private def history_topic(*, author : User, created_at : Time = 30.minutes.ago) : Topic
  node = SaveNode.create!(name: "History", slug: "history", summary: "History", color: "#0284c7", position: 0)

  Timecop.freeze(created_at) do
    CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Original title", content: "Original body")
  end
end

describe "Content history" do
  it "seeds only missing history without changing content and remains safe to rerun after fifteen minutes" do
    author = UserFactory.create
    topic = history_topic(author: author)
    comment = CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Existing comment")
    existing_topic = CreateTopic.create!(user_id: author.id, node_id: topic.node_id, title: "Already recorded", content: "Keep this history")
    existing_revision = ContentRevisionQuery.new.for_source(existing_topic).first

    ContentRevisionQuery.new.for_source(topic).delete
    ContentRevisionQuery.new.for_source(comment).delete
    notification_count = NotificationQuery.new.select_count
    task = Db::Fix::ContentRevisions.new
    task.output = IO::Memory.new
    seeded_at = Time.utc.at_beginning_of_minute + 30.minutes

    Timecop.freeze(seeded_at) { task.call }

    topic_revision = ContentRevisionQuery.new.for_source(topic).first
    topic_revision.title.should eq(topic.title)
    topic_revision.content.should eq(topic.content)
    topic_revision.editor_id.should eq(author.id)
    topic_revision.created_at.should eq(seeded_at)
    comment_revision = ContentRevisionQuery.new.for_source(comment).first
    comment_revision.title.should be_nil
    comment_revision.content.should eq(comment.content)
    comment_revision.editor_id.should eq(author.id)
    comment_revision.created_at.should eq(seeded_at)

    Timecop.freeze(seeded_at + 30.minutes) { task.call }

    ContentRevisionQuery.new.for_source(topic).results.map(&.id).should eq([topic_revision.id])
    ContentRevisionQuery.new.for_source(comment).results.map(&.id).should eq([comment_revision.id])
    ContentRevisionQuery.new.for_source(existing_topic).results.map(&.id).should eq([existing_revision.id])
    ContentRevisionQuery.new.for_source(existing_topic).first.created_at.should eq(existing_revision.created_at)

    saved_topic = TopicQuery.find(topic.id)
    saved_topic.content.should eq(topic.content)
    saved_topic.updated_at.should eq(topic.updated_at)
    saved_topic.edited_at.should eq(topic.edited_at)
    saved_comment = CommentQuery.find(comment.id)
    saved_comment.content.should eq(comment.content)
    saved_comment.updated_at.should eq(comment.updated_at)
    saved_comment.edited_at.should eq(comment.edited_at)
    NotificationQuery.new.select_count.should eq(notification_count)
  end

  it "spaces snapshots fifteen minutes apart without extending the interval for skipped edits" do
    author = UserFactory.create
    editor = UserFactory.create
    created_at = Time.utc(2026, 12, 3, 10)
    topic = history_topic(author: author, created_at: created_at)
    comment = Timecop.freeze(created_at) do
      CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Original comment")
    end

    Timecop.freeze(created_at + 15.minutes - 1.microsecond) do
      topic = UpdateTopic.update!(topic, title: "Quick title edit", content: "Quick body edit", actor_id: editor.id)
      comment = UpdateComment.update!(comment, content: "Quick comment edit", actor_id: editor.id)
    end

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)
    ContentRevisionQuery.new.for_source(comment).select_count.should eq(1)
    ContentRevisionQuery.new.for_source(topic).first.content.should eq("Original body")
    ContentRevisionQuery.new.for_source(comment).first.content.should eq("Original comment")
    TopicQuery.find(topic.id).content.should eq("Quick body edit")
    CommentQuery.find(comment.id).content.should eq("Quick comment edit")
    topic.edited_at.should_not be_nil
    comment.edited_at.should_not be_nil

    Timecop.freeze(created_at + 15.minutes) do
      topic = UpdateTopic.update!(topic, title: "After snapshot interval", content: "Recorded body", actor_id: editor.id)
      comment = UpdateComment.update!(comment, content: "Recorded comment", actor_id: editor.id)
    end

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(2)
    ContentRevisionQuery.new.for_source(comment).select_count.should eq(2)
    topic_revision = ContentRevisionQuery.new.for_source(topic).id.desc_order.first
    topic_revision.title.should eq("After snapshot interval")
    topic_revision.content.should eq("Recorded body")
    topic_revision.editor_id.should eq(editor.id)
    comment_revision = ContentRevisionQuery.new.for_source(comment).id.desc_order.first
    comment_revision.content.should eq("Recorded comment")
    comment_revision.editor_id.should eq(editor.id)

    Timecop.freeze(created_at + 30.minutes - 1.microsecond) do
      topic = UpdateTopic.update!(topic, content: "Skipped body edit", actor_id: author.id)
      comment = UpdateComment.update!(comment, content: "Skipped comment edit", actor_id: author.id)
    end

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(2)
    ContentRevisionQuery.new.for_source(comment).select_count.should eq(2)

    Timecop.freeze(created_at + 30.minutes) do
      UpdateTopic.update!(topic, content: "Another body edit", actor_id: author.id)
      UpdateComment.update!(comment, content: "Another comment edit", actor_id: author.id)
    end

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(3)
    ContentRevisionQuery.new.for_source(comment).select_count.should eq(3)
    ContentRevisionQuery.new.for_source(topic).id.asc_order.results.map(&.content).should eq(["Original body", "Recorded body", "Another body edit"])
    ContentRevisionQuery.new.for_source(comment).id.asc_order.results.map(&.content).should eq(["Original comment", "Recorded comment", "Another comment edit"])
  end

  it "saves the author's initial topic version on creation and records subsequent editors" do
    author = UserFactory.create
    editor = UserFactory.create
    topic = history_topic(author: author)

    initial = ContentRevisionQuery.new.for_source(topic).first
    initial.editor_id.should eq(author.id)
    initial.title.should eq("Original title")
    initial.content.should eq("Original body")
    topic.edited_at.should be_nil

    topic = UpdateTopic.update!(topic, title: "Changed title", actor_id: author.id)
    revisions = ContentRevisionQuery.new.for_source(topic).id.asc_order.results

    revisions.size.should eq(2)
    revisions[0].id.should eq(initial.id)
    revisions[0].editor_id.should eq(author.id)
    revisions[0].title.should eq("Original title")
    revisions[0].content.should eq("Original body")
    revisions[1].editor_id.should eq(author.id)
    revisions[1].title.should eq("Changed title")
    revisions[1].content.should eq("Original body")

    topic = Timecop.freeze(revisions.last.created_at + 15.minutes) do
      UpdateTopic.update!(topic, content: "Body edited by admin", actor_id: editor.id)
    end
    latest = ContentRevisionQuery.new.for_source(topic).id.desc_order.first

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(3)
    latest.editor_id.should eq(editor.id)
    latest.title.should eq("Changed title")
    latest.content.should eq("Body edited by admin")
  end

  it "ignores unchanged content and non-content updates and rolls back history with its source" do
    author = UserFactory.create
    topic = history_topic(author: author)

    UpdateTopic.update!(topic, content: topic.content, title: topic.title, actor_id: author.id)
    Topic::SaveOperation.update!(topic, pinned_at: Time.utc, closed_at: Time.utc, closed_by_id: author.id)

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)

    UpdateTopic.update(topic, title: "x" * (Topic::MAX_TITLE_LENGTH + 1), actor_id: topic.user_id) do |operation, _|
      operation.saved?.should be_false
    end

    ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)

    AppDatabase.transaction do
      UpdateTopic.update!(topic, content: "Rolled back", actor_id: author.id)
      ContentRevisionQuery.new.for_source(topic).select_count.should eq(2)
      AppDatabase.rollback
    end

    TopicQuery.find(topic.id).content.should eq("Original body")
    ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)
  end

  it "rolls back the initial version when creation rolls back and skips invalid creation" do
    author = UserFactory.create

    AppDatabase.transaction do
      topic = history_topic(author: author)
      ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)
      AppDatabase.rollback
    end

    ContentRevisionQuery.new.any?.should be_false

    CreateComment.create(user_id: author.id, content: "") do |operation, _|
      operation.saved?.should be_false
    end

    ContentRevisionQuery.new.any?.should be_false
  end

  it "saves initial root comment and reply versions with their respective authors" do
    author = UserFactory.create
    responder = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/comment-initial-history", content: "Document")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_section_id: section.id, content: "Original root")
    reply = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "Original reply")

    [root, reply].each do |comment|
      revisions = ContentRevisionQuery.new.for_source(comment).results
      revisions.size.should eq(1)
      revisions.first.editor_id.should eq(comment.user_id)
      revisions.first.content.should eq(comment.content)
      revisions.first.title.should be_nil
      revisions.first.topic_id.should be_nil
      comment.edited_at.should be_nil
    end

    AppDatabase.transaction do
      rolled_back = ReplyToComment.create!(user_id: responder.id, parent_id: root.id, content: "Rolled back reply")
      ContentRevisionQuery.new.for_source(rolled_back).select_count.should eq(1)
      AppDatabase.rollback
    end

    ContentRevisionQuery.new.select_count.should eq(2)
  end

  it "preserves the current database content when an old instance edits only the title and records its editor" do
    author = UserFactory.create
    topic = history_topic(author: author)
    stale = TopicQuery.find(topic.id)

    UpdateTopic.update!(topic, content: "First edit", actor_id: author.id)
    previous_revision = ContentRevisionQuery.new.for_source(topic).id.desc_order.first
    Timecop.freeze(previous_revision.created_at + 15.minutes) do
      UpdateTopic.update!(stale, title: "Second edit", actor_id: stale.user_id)
    end

    revisions = ContentRevisionQuery.new.for_source(topic).id.asc_order.results

    revisions.size.should eq(3)
    revisions.last.content.should eq("First edit")
    revisions.last.title.should eq("Second edit")
    revisions.last.editor_id.should eq(author.id)
  end

  it "requires an actor for title and body changes even when the snapshot interval has not elapsed" do
    author = UserFactory.create
    created_at = Time.utc
    topic = history_topic(author: author, created_at: created_at)
    comment = Timecop.freeze(created_at) do
      CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Original comment")
    end

    [1.minute, 16.minutes].each do |age|
      Timecop.freeze(created_at + age) do
        UpdateTopic.update(topic, title: "Missing title editor") do |operation, _|
          operation.saved?.should be_false
          operation.actor_id.errors.should_not be_empty
        end
        UpdateTopic.update(topic, content: "Missing topic editor") do |operation, _|
          operation.saved?.should be_false
          operation.actor_id.errors.should_not be_empty
        end
        UpdateComment.update(comment, content: "Missing comment editor") do |operation, _|
          operation.saved?.should be_false
          operation.actor_id.errors.should_not be_empty
        end
        Topic::SaveOperation.update(topic, title: "Missing base operation editor") do |operation, _|
          operation.saved?.should be_false
          operation.actor_id.errors.should_not be_empty
        end
        Comment::SaveOperation.update(comment, content: "Missing base operation editor") do |operation, _|
          operation.saved?.should be_false
          operation.actor_id.errors.should_not be_empty
        end
      end
    end

    saved_topic = TopicQuery.find(topic.id)
    saved_topic.title.should eq("Original title")
    saved_topic.content.should eq("Original body")
    saved_topic.edited_at.should be_nil
    saved_comment = CommentQuery.find(comment.id)
    saved_comment.content.should eq("Original comment")
    saved_comment.edited_at.should be_nil
    ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)
    ContentRevisionQuery.new.for_source(comment).select_count.should eq(1)

    SaveContentRevision.create(topic_id: topic.id, content: "Missing snapshot editor") do |operation, _|
      operation.saved?.should be_false
      operation.editor_id.errors.should_not be_empty
    end
    ContentRevisionQuery.new.for_source(topic).select_count.should eq(1)

    UpdateTopic.update!(topic, title: topic.title, content: topic.content).id.should eq(topic.id)
    UpdateComment.update!(comment, content: comment.content).id.should eq(comment.id)
  end

  it "retains history with an unknown editor after the editor is physically deleted" do
    author = UserFactory.create
    editor = UserFactory.create
    topic = history_topic(author: author)
    UpdateTopic.update!(topic, content: "Edited body", actor_id: editor.id)
    revision_id = ContentRevisionQuery.new.for_source(topic).id.desc_order.first.id

    User::BaseQuery.new.id(editor.id).delete

    revision = ContentRevisionQuery.new.id(revision_id).preload_editor.first
    revision.editor_id.should be_nil
    revision.editor.should be_nil
    revision.content.should eq("Edited body")
    TopicQuery.find(topic.id).content.should eq("Edited body")
    ContentHistory::VersionLabel.new(revision: revision).context(time_zone_context).render_to_string.should contain("编辑者未知")
  end

  it "keeps comment snapshots but not withdrawal, reaction or document edits" do
    author = UserFactory.create
    topic = history_topic(author: author)
    comment = CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Original comment")
    updated = Timecop.freeze(comment.created_at + 16.minutes) do
      UpdateComment.update!(comment, content: "Changed comment", actor_id: author.id)
    end
    revisions = ContentRevisionQuery.new.for_source(comment).id.asc_order.results

    revisions.map(&.content).should eq(["Original comment", "Changed comment"])
    revisions.map(&.editor_id).should eq([author.id, author.id])
    revisions.all? { |revision| revision.title.nil? && revision.topic_id.nil? }.should be_true

    Comment::SaveOperation.update!(updated, withdrawn: true)
    UpdateCommentReactionCounts.update!(updated.reload, reaction_counts: Comment::ReactionCounts.from_json("{}"))
    doc = SaveDoc.create!(path_index: "/docs/history", content: "Doc original")
    SaveDoc.update!(doc, content: "Doc edit")

    ContentRevisionQuery.new.for_source(comment).select_count.should eq(2)
    ContentRevisionQuery.new.select_count.should eq(3)
  end

  it "allows only authors and administrators to list and preview versions" do
    author = UserFactory.create
    stranger = UserFactory.create
    admin = User::SaveOperation.update!(UserFactory.create, role: :admin)
    topic = history_topic(author: author)

    UpdateTopic.update!(topic, content: "**Changed body**", actor_id: admin.id)

    revision = ContentRevisionQuery.new.for_source(topic).id.desc_order.first
    paths = ["/content_history?topic_id=#{topic.id}", "/content_history/#{revision.id}", "/content_history/#{revision.id}?show_diff=true"]

    paths.each do |path|
      separator = path.includes?("?") ? "&" : "?"
      client = ApiClient.new.headers("HX-Request-Type": "partial")

      client.get(path).status_code.should eq(401)
      client.get("#{path}#{separator}backdoor_user_id=#{stranger.id}").status_code.should eq(403)

      [author, admin].each do |viewer|
        response = client.get("#{path}#{separator}backdoor_user_id=#{viewer.id}")
        response.status_code.should eq(200)
        response.headers["Cache-Control"].should eq("no-store")
      end
    end

    response = ApiClient.new.get("/content_history/#{revision.id}?backdoor_user_id=#{author.id}")
    response.body.should contain("<strong>Changed body</strong>")

    DeleteTopic.delete!(TopicQuery.find(topic.id))

    paths.each do |path|
      separator = path.includes?("?") ? "&" : "?"
      [author, admin].each do |viewer|
        ApiClient.new.get("#{path}#{separator}backdoor_user_id=#{viewer.id}").status_code.should eq(404)
      end
    end
  end

  it "denies both endpoints when a comment is withdrawn, deleted or its target is inaccessible" do
    author = UserFactory.create
    admin = User::SaveOperation.update!(UserFactory.create, role: :admin)
    doc = SaveDoc.create!(path_index: "/docs/private-history", content: "Doc")
    comment = CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.doc_id(doc.id).first.id, content: "Original")
    comment = Timecop.freeze(comment.created_at + 16.minutes) do
      UpdateComment.update!(comment, content: "Updated", actor_id: author.id)
    end
    revision = ContentRevisionQuery.new.for_source(comment).id.desc_order.first
    paths = ["/content_history?comment_id=#{comment.id}", "/content_history/#{revision.id}", "/content_history/#{revision.id}?show_diff=true"]

    SetCommentWithdrawal.run!(comment_id: comment.id, actor: author, withdrawn: true)

    [author, admin].each do |viewer|
      paths.each do |path|
        separator = path.includes?("?") ? "&" : "?"
        ApiClient.new.get("#{path}#{separator}backdoor_user_id=#{viewer.id}").status_code.should eq(404)
      end
    end

    SetCommentWithdrawal.run!(comment_id: comment.id, actor: author, withdrawn: false)
    SaveDoc.update!(doc, content: nil)

    paths.each do |path|
      separator = path.includes?("?") ? "&" : "?"
      ApiClient.new.get("#{path}#{separator}backdoor_user_id=#{admin.id}").status_code.should eq(404)
    end

    doc = SaveDoc.update!(doc.reload, content: "Restored")
    DeleteComment.delete!(comment.reload)

    paths.each do |path|
      separator = path.includes?("?") ? "&" : "?"
      ApiClient.new.get("#{path}#{separator}backdoor_user_id=#{admin.id}").status_code.should eq(404)
    end
  end

  it "paginates saved versions and keeps previews read-only" do
    author = UserFactory.create
    topic = history_topic(author: author)

    (App::SMALL_PER_PAGE + 1).times do |index|
      topic = Timecop.freeze(topic.created_at + (15 * (index + 1)).minutes) do
        UpdateTopic.update!(topic, content: "Version #{index}", actor_id: author.id)
      end
    end

    response = ApiClient.new.get("/content_history?topic_id=#{topic.id}&backdoor_user_id=#{author.id}&locale=en")
    document = XML.parse_html(response.body)
    document.xpath_nodes("//button[contains(@hx-get, '/content_history/')]").size.should eq(App::SMALL_PER_PAGE)
    document.xpath_node("//button[contains(@hx-get, 'page=2')]").should_not be_nil
    ContentRevisionQuery.new.for_source(topic).select_count.should eq(App::SMALL_PER_PAGE + 2)

    revision = SaveContentRevision.create!(topic_id: topic.id, editor_id: author.id, content: "<script>alert(1)</script>\n\n**Safe** #1234")
    notices = NotificationQuery.new.select_count
    references = TopicReferenceQuery.new.select_count
    read = TopicReadQuery.new.user_id(author.id).topic_id(topic.id).first
    response = ApiClient.new.get("/content_history/#{revision.id}?backdoor_user_id=#{author.id}")

    response.body.should contain("<strong>Safe</strong>")
    response.body.should_not contain("<script>")
    NotificationQuery.new.select_count.should eq(notices)
    TopicReferenceQuery.new.select_count.should eq(references)
    TopicReadQuery.new.id(read.id).first.updated_at.should eq(read.updated_at)
  end

  it "compares a saved version with the previous snapshot of the same topic, not the live body" do
    author = UserFactory.create
    topic = history_topic(author: author)
    original = ContentRevisionQuery.new.for_source(topic).first
    CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Unrelated comment snapshot")
    topic = UpdateTopic.update!(topic, content: "First recorded edit", actor_id: author.id)
    selected = ContentRevisionQuery.new.for_source(topic).id.desc_order.first
    topic = UpdateTopic.update!(topic, content: "当前正文 👍", actor_id: author.id)
    ContentRevisionQuery.new.for_source(topic).select_count.should eq(2)
    snapshots = ContentRevisionQuery.new.select_count
    notices = NotificationQuery.new.select_count
    references = TopicReferenceQuery.new.select_count
    read = TopicReadQuery.new.user_id(author.id).topic_id(topic.id).first
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    path = "/content_history/#{selected.id}?backdoor_user_id=#{author.id}"
    preview = client.get(path)
    button = XML.parse_html(preview.body).xpath_node("//button[@hx-target='#content-history-preview']").not_nil!

    button.content.should eq("与前一版本比较")
    button["hx-get"].should contain("show_diff=true")
    button["hx-push-url"].should eq("false")

    response = client.get("#{path}&show_diff=true")
    document = XML.parse_html(response.body)
    response.status_code.should eq(200)
    document.xpath_nodes("//del").should_not be_empty
    document.xpath_nodes("//ins").should_not be_empty
    previous = XML.parse_html(response.body).xpath_node("//pre").not_nil!
    previous.xpath_nodes(".//ins").each(&.unlink)
    previous.content.should eq("Original body")
    current = XML.parse_html(response.body).xpath_node("//pre").not_nil!
    current.xpath_nodes(".//del").each(&.unlink)
    current.content.should eq("First recorded edit")
    back = document.xpath_node("//button[@hx-target='#content-history-preview']").not_nil!
    back.content.should eq("预览原版本")
    back["hx-get"].should contain("show_diff=false")
    ContentRevisionQuery.new.select_count.should eq(snapshots)
    NotificationQuery.new.select_count.should eq(notices)
    TopicReferenceQuery.new.select_count.should eq(references)
    TopicReadQuery.find(read.id).updated_at.should eq(read.updated_at)

    response = client.get(back["hx-get"] + "&backdoor_user_id=#{author.id}")
    response.status_code.should eq(200)
    response.body.should contain("First recorded edit")
    XML.parse_html(response.body).xpath_node("//del | //ins").should be_nil

    ["", "&show_diff=true"].each do |suffix|
      response = client.get("/content_history/#{original.id}?backdoor_user_id=#{author.id}#{suffix}")
      response.status_code.should eq(200)
      response.body.should contain("Original body")
      XML.parse_html(response.body).xpath_node("//span[text()='初始版本']").should_not be_nil
      XML.parse_html(response.body).xpath_node("//button[@hx-target='#content-history-preview']").should be_nil
      XML.parse_html(response.body).xpath_node("//del | //ins").should be_nil
    end
  end

  it "compares comment snapshots without using another comment's history or the live body" do
    author = UserFactory.create
    topic = history_topic(author: author)
    comment = Timecop.freeze(topic.created_at) do
      CreateComment.create!(user_id: author.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Original comment")
    end
    CreateComment.create!(user_id: author.id, comment_section_id: comment.comment_section_id, content: "Unrelated comment snapshot")
    comment = UpdateComment.update!(comment, content: "Recorded comment", actor_id: author.id)
    selected = ContentRevisionQuery.new.for_source(comment).id.desc_order.first
    UpdateComment.update!(comment, content: "Current comment", actor_id: author.id)

    response = ApiClient.new.get("/content_history/#{selected.id}?show_diff=true&backdoor_user_id=#{author.id}")
    response.status_code.should eq(200)
    document = XML.parse_html(response.body)
    document.xpath_nodes("//del").map(&.content).join.should eq("Original comment")
    document.xpath_nodes("//ins").map(&.content).join.should eq("Recorded comment")
  end

  it "escapes HTML in comparisons and handles identical empty and oversized bodies" do
    html = ContentHistory::Diff.new(previous: "删除的中文❤️<script>alert(1)</script>", current: "新增的中文👍").context(time_zone_context).render_to_string
    html.should_not contain("<script>")
    html.should contain("&lt;")
    previous = XML.parse_html(html).xpath_node("//pre").not_nil!
    previous.xpath_nodes(".//ins").each(&.unlink)
    previous.content.should eq("删除的中文❤️<script>alert(1)</script>")
    current = XML.parse_html(html).xpath_node("//pre").not_nil!
    current.xpath_nodes(".//del").each(&.unlink)
    current.content.should eq("新增的中文👍")

    html = ContentHistory::Diff.new(previous: "相同", current: "相同").context(time_zone_context).render_to_string
    html.should contain("此版本与前一个版本一致")
    XML.parse_html(html).xpath_node("//del | //ins").should be_nil
    html = ContentHistory::Diff.new(previous: "", current: "新增正文").context(time_zone_context).render_to_string
    XML.parse_html(html).xpath_nodes("//ins").map(&.content).join.should eq("新增正文")
    html = ContentHistory::Diff.new(previous: "删除正文", current: "").context(time_zone_context).render_to_string
    XML.parse_html(html).xpath_nodes("//del").map(&.content).join.should eq("删除正文")
    html = ContentHistory::Diff.new(previous: "旧" * 2000, current: "新" * 2000).context(time_zone_context).render_to_string
    XML.parse_html(html).xpath_nodes("//del").map(&.content).join.should eq("旧" * 2000)
    XML.parse_html(html).xpath_nodes("//ins").map(&.content).join.should eq("新" * 2000)
    html = ContentHistory::Diff.new(previous: "a" * 500_001, current: "b" * 500_001).context(time_zone_context).render_to_string
    html.should contain("正文较长，暂不生成差异")
    XML.parse_html(html).xpath_node("//pre").should be_nil
  end

  it "renders separate hunks for distant edits and keeps each diff line within its byte length" do
    previous = (1..30).map { |number| "line #{number}\n" }.join
    current = previous.sub("line 4\n", "edited 4\n").sub("line 25\n", "edited 25\n")
    html = ContentHistory::Diff.new(previous: previous, current: current).context(time_zone_context).render_to_string
    document = XML.parse_html(html)

    document.xpath_nodes("//pre").size.should eq(2)
    document.xpath_nodes("//del").map(&.content).should eq(["line 4\n", "line 25\n"])
    document.xpath_nodes("//ins").map(&.content).should eq(["edited 4\n", "edited 25\n"])
  end

  it "shows the menu only to eligible viewers without replacing the edit control" do
    author = UserFactory.create
    stranger = UserFactory.create
    topic = history_topic(author: author)
    topic = UpdateTopic.update!(topic, content: "Edited", actor_id: author.id)

    [author, stranger].each do |viewer|
      html = Shared::EditHistory.new(record: topic, label: "Edited", current_user: viewer).context(time_zone_context).render_to_string

      html.should contain("Edited")
      html.includes?("hx-get").should eq(viewer.id == author.id)
      html.should_not contain("<details")
    end
  end
end
