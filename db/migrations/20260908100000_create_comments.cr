class CreateComments::V20260908100000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :comments do
      primary_key id : Int64

      # 评论所属的唯一评论区。Doc 和 Topic 均通过 CommentSection 共用 comments 表。
      add_belongs_to comment_section : CommentSection, on_delete: :cascade

      # 直接回复的评论；顶级评论为 NULL。
      add_belongs_to parent : Comment?, on_delete: :cascade

      # 所属分支的顶级评论；顶级评论为 NULL，同一分支的所有后代均指向同一个 root。
      add_belongs_to root : Comment?, on_delete: :cascade
      add_belongs_to user : User, on_delete: :cascade
      add content : String
      # 只缓存正文；用户资料、投票和操作按钮仍动态渲染。
      add content_html : String?
      # 撤回保留正文和楼层，恢复后仍可继续编辑。
      add withdrawn : Bool, default: false

      # 只在评论正文确实被修改时写入；投票和计数器更新不会影响它。
      add edited_at : Time?
      add soft_deleted_at : Time?, index: true

      # 当前作用域内的显示楼层：顶级评论按 CommentSection 编号，子评论按 root 分支编号。
      # assign_comment_floor BEFORE INSERT trigger 自动分配该值。
      add floor : Int32

      # 仅根评论使用，记录该分支已分配的最大子评论楼层。
      # 新增子评论时，assign_comment_floor trigger 原子自增它，并将新值写入子评论的 floor。
      add floor_counter : Int32, default: 0

      # 整个根评论分支未软删除的后代总数，由基于 root_id 的 counter triggers 维护。
      # 新增或恢复时递增，软删除或物理删除未软删除记录时递减。
      add descendants_count : Int32, default: 0

      # 当前评论未软删除的直接子评论数，由基于 parent_id 的 counter triggers 维护。
      # 新增或恢复时递增，软删除或物理删除未软删除记录时递减。
      add children_count : Int32, default: 0

      # 各 emoji 票数的反规范化汇总，由投票事务同步维护，避免渲染时逐票聚合。
      add reaction_counts : JSON::Any, default: JSON.parse({
        "❤️" => 0, "👍" => 0, "👎" => 0, "😄" => 0, "😕" => 0, "👀️" => 0, "🎉" => 0,
      }.to_json)
      add_timestamps
    end

    # 根据各表情的缓存计数生成净分，计数变化时由数据库自动更新。
    execute <<-SQL
      ALTER TABLE comments
      ADD score integer GENERATED ALWAYS AS (
        COALESCE((reaction_counts ->> '👍')::integer, 0)
        + COALESCE((reaction_counts ->> '❤️')::integer, 0)
        - COALESCE((reaction_counts ->> '👎')::integer, 0)
      ) STORED NOT NULL
      SQL

    require_nullability_relation(:both_null_or_both_non_null, :comments, ["parent_id", "root_id"])

    create_index(
      :comments,
      [:comment_section_id, :floor],
      unique: true,
      where_raw: "parent_id IS NULL"
    )

    create_index :comments, [:root_id, :floor], unique: true
    create_index :comments, [:comment_section_id, :score, :id], where_raw: "soft_deleted_at IS NULL"
    create_index :comments, [:root_id, :score, :id], where_raw: "soft_deleted_at IS NULL"

    execute <<-SQL
      CREATE INDEX comments_content_pgroonga_index
      ON comments USING pgroonga (content)
      WHERE soft_deleted_at IS NULL
      SQL

    add_counters_for(
      source_table: "comments",
      source_foreign_key: "parent_id",
      target_table: "comments",
      target_counter_column: "children_count",
      soft_delete_column: "soft_deleted_at"
    )

    add_counters_for(
      source_table: "comments",
      source_foreign_key: "root_id",
      target_table: "comments",
      target_counter_column: "descendants_count",
      soft_delete_column: "soft_deleted_at"
    )

    # 只统计未软删除的根评论；撤回仍占据楼层，也仍参与分页。
    add_counters_for(
      source_table: "comments",
      source_foreign_key: "comment_section_id",
      target_table: "comment_sections",
      target_counter_column: "root_comments_count",
      soft_delete_column: "soft_deleted_at",
      when: "parent_id IS NULL"
    )

    create_function "assign_comment_floor", <<-SQL
      BEGIN
        IF NEW.parent_id IS NULL THEN
          UPDATE comment_sections
          SET floor_counter = floor_counter + 1
          WHERE id = NEW.comment_section_id
          RETURNING floor_counter INTO NEW.floor;
        ELSE
          UPDATE comments
          SET floor_counter = floor_counter + 1
          WHERE id = NEW.root_id
          RETURNING floor_counter INTO NEW.floor;
        END IF;

        RETURN NEW;
      END;
      SQL

    create_trigger(
      :comments,
      "assign_comment_floor_before_insert",
      "assign_comment_floor",
      on: [:insert]
    )

    create_function "record_topic_reply", <<-SQL
      BEGIN
        -- 原子递增，并直接记录本次新增回复的作者和时间；不修改主题 updated_at。
        UPDATE topics AS topic
        SET replies_count = topic.replies_count + 1,
            last_reply_id = NEW.id,
            last_reply_user_id = NEW.user_id,
            last_active_at = NEW.created_at
        FROM comment_sections AS thread
        WHERE thread.id = NEW.comment_section_id AND topic.id = thread.topic_id;

        RETURN NULL;
      END;
      SQL

    create_trigger(
      :comments,
      "record_topic_reply_after_insert",
      "record_topic_reply",
      callback: :after,
      on: [:insert]
    )
  end

  def rollback : Nil
    drop_trigger :comments, "record_topic_reply_after_insert"
    drop_function "record_topic_reply"

    drop_trigger :comments, "assign_comment_floor_before_insert"
    drop_function "assign_comment_floor"

    remove_counters_for(
      source_table: "comments",
      target_table: "comment_sections",
      target_counter_column: "root_comments_count"
    )

    remove_counters_for(
      source_table: "comments",
      target_table: "comments",
      target_counter_column: "descendants_count",
    )

    remove_counters_for(
      source_table: "comments",
      target_table: "comments",
      target_counter_column: "children_count",
    )

    drop :comments
  end
end
