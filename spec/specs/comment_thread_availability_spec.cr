require "../spec_helper"
require "../../tasks/db/fix/comment_thread_availability"

private def availability_topic(*, author : User) : Topic
  node = SaveNode.create!(name: "评论区状态", slug: "thread-availability", summary: "测试", color: "#16a34a", position: 0)

  CreateTopic.create!(user_id: author.id, node_id: node.id, title: "评论区状态", content: "正文")
end

private def wait_for_availability_lock(*, query_pattern : String) : Nil
  deadline = Time.instant + 5.seconds

  loop do
    AppDatabase.exec "SELECT pg_stat_clear_snapshot()"

    waiting = AppDatabase.query_one(
      <<-SQL, query_pattern, as: Bool
        SELECT EXISTS (
          SELECT 1 FROM pg_stat_activity
          WHERE datname = current_database() AND pid <> pg_backend_pid()
            AND wait_event_type = 'Lock' AND query ILIKE $1
        )
        SQL
    )

    return if waiting

    raise "Expected a write to wait for the availability lock" if Time.instant >= deadline

    sleep 1.millisecond
  end
end

describe "Comment thread availability" do
  it "backfills existing threads, synchronizes source state and rolls back" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA comment_thread_availability_spec"
      AppDatabase.exec "SET LOCAL search_path TO comment_thread_availability_spec"
      AppDatabase.exec "CREATE TABLE topics (id bigint PRIMARY KEY, soft_deleted_at timestamptz)"
      AppDatabase.exec "CREATE TABLE docs (id bigint PRIMARY KEY, content text)"
      AppDatabase.exec <<-SQL
        CREATE TABLE comment_threads (
          id bigint PRIMARY KEY,
          topic_id bigint UNIQUE REFERENCES topics(id),
          doc_id bigint UNIQUE REFERENCES docs(id),
          floor_counter integer NOT NULL DEFAULT 0,
          updated_at timestamptz NOT NULL DEFAULT now(),
          CHECK ((topic_id IS NULL) <> (doc_id IS NULL))
        )
        SQL
      AppDatabase.exec "INSERT INTO topics VALUES (1, NULL), (2, now())"
      AppDatabase.exec "INSERT INTO docs VALUES (3, '正文'), (4, NULL), (5, '')"
      AppDatabase.exec "INSERT INTO comment_threads (id, topic_id, doc_id) VALUES (1, 1, NULL), (2, 2, NULL), (3, NULL, 3), (4, NULL, 4), (5, NULL, 5)"

      updated_at = AppDatabase.query_all("SELECT updated_at FROM comment_threads ORDER BY id", as: Time)
      migration = AddCommentThreadTargetAvailability::V20261127120000.new

      migration.migrate
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.query_all("SELECT target_available FROM comment_threads ORDER BY id", as: Bool).should eq([true, false, true, false, true])
      AppDatabase.query_all("SELECT updated_at FROM comment_threads ORDER BY id", as: Time).should eq(updated_at)

      AppDatabase.exec "UPDATE topics SET soft_deleted_at = now() WHERE id = 1"
      AppDatabase.exec "UPDATE topics SET soft_deleted_at = NULL WHERE id = 2"
      AppDatabase.exec "UPDATE docs SET content = NULL WHERE id = 3"
      AppDatabase.exec "UPDATE docs SET content = '' WHERE id = 4"
      AppDatabase.exec "UPDATE comment_threads SET floor_counter = floor_counter + 1 WHERE id = 1"

      AppDatabase.query_all("SELECT target_available FROM comment_threads ORDER BY id", as: Bool).should eq([false, true, false, true, true])
      AppDatabase.query_all("SELECT updated_at FROM comment_threads ORDER BY id", as: Time).should eq(updated_at)

      migration.reset_prepared_statements
      migration.rollback
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.query_one("SELECT count(*) FROM pg_attribute WHERE attrelid = 'comment_threads'::regclass AND attname = 'target_available' AND NOT attisdropped", as: Int64).should eq(0)
      AppDatabase.query_one("SELECT count(*) FROM pg_proc WHERE pronamespace = 'comment_thread_availability_spec'::regnamespace", as: Int64).should eq(0)
      AppDatabase.query_one("SELECT count(*) FROM pg_trigger WHERE tgrelid IN ('topics'::regclass, 'docs'::regclass, 'comment_threads'::regclass) AND NOT tgisinternal", as: Int64).should eq(0)

      AppDatabase.rollback
    end
  end

  it "keeps topic availability separate from comment deletion, withdrawal and topic closure" do
    author = UserFactory.create
    topic = availability_topic(author: author)
    thread = CommentThreadQuery.new.topic_id(topic.id).first
    root = CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "根评论")
    child = ReplyToComment.create!(user_id: author.id, parent_id: root.id, content: "子评论")
    deleted_root = CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "独立删除")

    thread.target_available?.should be_true
    SetCommentWithdrawal.run!(comment_id: root.id, actor: author, withdrawn: true)
    DeleteComment.delete!(deleted_root)

    thread.reload.target_available?.should be_true
    CommentQuery.new.publicly_visible_comments.id.asc_order.map(&.id).should eq([root.id, child.id])

    Topic::SaveOperation.update!(topic, closed_at: Time.utc, closed_by_id: author.id)

    thread.reload.target_available?.should be_true

    DeleteTopic.delete!(topic)

    thread.reload.target_available?.should be_false
    thread.target_visible?.should be_false
    CommentQuery.new.publicly_visible_comments.any?.should be_false
    CommentQuery.find(root.id).soft_deleted_at.should be_nil
    CommentQuery.find(child.id).soft_deleted_at.should be_nil
    thread.reload.root_comments_count.should eq(1)

    TopicQuery.new.only_soft_deleted.id(topic.id).first.restore

    thread.reload.target_available?.should be_true
    thread.target_visible?.should be_true
    thread.reload.updated_at.should eq(thread.updated_at)
    CommentQuery.new.publicly_visible_comments.id.asc_order.map(&.id).should eq([root.id, child.id])
    CommentQuery.new.only_soft_deleted.id(deleted_root.id).any?.should be_true
    CommentQuery.find(root.id).withdrawn?.should be_true
  end

  it "tracks NULL and empty document content through document saves and synchronization" do
    author = UserFactory.create
    doc = SaveDoc.create!(path_index: "/docs/availability", content: "")
    thread = CommentThreadQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "保留评论")
    deleted = CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "删除评论")

    DeleteComment.delete!(deleted)
    thread.target_available?.should be_true
    SaveDoc.update!(doc, content: nil)

    thread.reload.target_available?.should be_false
    thread.target_visible?.should be_false
    CommentQuery.new.publicly_visible_comments.any?.should be_false
    root.reload.soft_deleted_at.should be_nil
    thread.reload.root_comments_count.should eq(1)

    DocContent.sync(doc.path_index, "")

    thread.reload.target_available?.should be_true
    thread.target_visible?.should be_true
    CommentQuery.new.publicly_visible_comments.map(&.id).should eq([root.id])

    SaveDoc.update!(doc, content: "修改正文")
    DocQuery.new.id(doc.id).update(view_count: 1)

    thread.reload.target_available?.should be_true
    thread.reload.updated_at.should eq(thread.updated_at)

    missing_doc = SaveDoc.create!(path_index: "/docs/availability-missing", content: nil)

    CommentThreadQuery.new.doc_id(missing_doc.id).first.target_available?.should be_false
  end

  it "rolls back cached availability with topic and document changes" do
    author = UserFactory.create
    topic = availability_topic(author: author)
    doc = SaveDoc.create!(path_index: "/docs/availability-rollback", content: "正文")
    topic_thread = CommentThreadQuery.new.topic_id(topic.id).first
    doc_thread = CommentThreadQuery.new.doc_id(doc.id).first

    AppDatabase.transaction do
      DeleteTopic.delete!(topic)
      SaveDoc.update!(doc, content: nil)

      topic_thread.reload.target_available?.should be_false
      doc_thread.reload.target_available?.should be_false
      AppDatabase.rollback
    end

    topic_thread.reload.target_available?.should be_true
    doc_thread.reload.target_available?.should be_true
    topic.reload.soft_deleted_at.should be_nil
    doc.reload.content.should eq(doc.content)
  end

  it "rebuilds cached availability without changing comments, counts, timestamps or notifications" do
    author = UserFactory.create
    topic = availability_topic(author: author)
    doc = SaveDoc.create!(path_index: "/docs/availability-rebuild", content: "正文")
    missing_doc = SaveDoc.create!(path_index: "/docs/availability-rebuild-missing", content: nil)
    topic_thread = CommentThreadQuery.new.topic_id(topic.id).first
    doc_thread = CommentThreadQuery.new.doc_id(doc.id).first
    missing_thread = CommentThreadQuery.new.doc_id(missing_doc.id).first
    comment = CreateComment.create!(user_id: author.id, comment_thread_id: doc_thread.id, content: "保留正文")
    deleted = CreateComment.create!(user_id: author.id, comment_thread_id: doc_thread.id, content: "已删除正文")

    DeleteComment.delete!(deleted)
    DeleteTopic.delete!(topic)

    threads = [topic_thread.reload, doc_thread.reload, missing_thread.reload]
    notifications_count = NotificationQuery.new.select_count

    # 模拟手动 SQL 误改缓存，验证重建只修复这个字段。
    AppDatabase.exec "UPDATE comment_threads SET target_available = NOT target_available"

    2.times { Db::Fix::CommentThreadAvailability.new.call }

    threads.map { |thread| thread.reload.target_available? }.should eq([false, true, false])

    threads.each do |thread|
      reloaded = thread.reload

      reloaded.root_comments_count.should eq(thread.root_comments_count)
      reloaded.floor_counter.should eq(thread.floor_counter)
      reloaded.updated_at.should eq(thread.updated_at)
    end

    comment.reload.content.should eq(comment.content)
    deleted.reload.soft_deleted_at.should_not be_nil
    CommentQuery.new.publicly_visible_comments.map(&.id).should eq([comment.id])
    NotificationQuery.new.select_count.should eq(notifications_count)
  end

  it "serializes comment counters and topic deletion without reversing their lock order" do
    author = UserFactory.create
    topic = availability_topic(author: author)
    thread = CommentThreadQuery.new.topic_id(topic.id).first
    comment_result = Channel(Exception?).new(1)
    deletion_result = Channel(Exception?).new(1)

    AppDatabase.transaction do
      CommentThreadQuery.new.id(thread.id).for_update.first

      spawn do
        CreateComment.create!(user_id: author.id, comment_thread_id: thread.id, content: "并发评论")
        comment_result.send(nil)
      rescue error
        comment_result.send(error)
      end

      wait_for_availability_lock(query_pattern: "%INSERT INTO %comments%")

      spawn do
        DeleteTopic.delete!(topic)
        deletion_result.send(nil)
      rescue error
        deletion_result.send(error)
      end

      wait_for_availability_lock(query_pattern: "%SELECT%FROM%comment_threads%FOR UPDATE%")
    end

    comment_result.receive.should be_nil
    deletion_result.receive.should be_nil
    thread.reload.root_comments_count.should eq(1)
    thread.reload.target_available?.should be_false
    CommentQuery.new.select_count.should eq(1)
    CommentQuery.new.publicly_visible_comments.any?.should be_false
  end
end
