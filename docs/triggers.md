# 数据库 Trigger 清单

按当前 migration 定义清点，包含评论区来源标题缓存。

这是一份源码清单，不是本地或线上数据库的实测结果。旧数据库实际安装的名称和数量，以文末的只读查询为准。

## 总数与更新方向

共 **35 个业务 trigger，调用 21 个不同的 trigger function**。全部是行级 trigger；不包含 PostgreSQL 为外键等约束生成的内部 trigger。

| Trigger 安装在哪张表 | 数量 | 可能更新的目标 |
|---|---:|---|
| `comments` | 14 | 父评论、根评论、评论区、所属主题，以及待插入评论的楼层 |
| `topics` | 14 | Space、Node、作者的主题计数，以及评论区可访问状态和来源标题 |
| `docs` | 1 | 评论区可访问状态 |
| `notifications` | 6 | 收件人的通知总数和未读数 |
| **合计** | **35** | |

评论相关部分是 `comments` 上的 14 个，加上来源状态／标题同步的 3 个，共 **17 个**。

```text
comments      -> comment_sections : floor_counter、root_comments_count
comments      -> comments         : 根评论的 floor_counter、descendants_count；父评论的 children_count
comments      -> topics           : replies_count、last_reply_id、last_reply_user_id、last_active_at
topics        -> comment_sections : target_available、source_title
docs          -> comment_sections : target_available
topics        -> spaces/nodes/users : topics_count
notifications -> users           : notifications_count、unread_notifications_count
```

箭头表示“某表的事件导致另一处数据变化”，不是加锁顺序。一个 trigger 可以更新多个目标；例如楼层分配根据根评论／子评论选择不同计数位置，但只计为一个 trigger。

来源标题字段和同步 trigger 已合并进原始 `CreateCommentSections::V20260908095000`，部署用的临时 migration 已删除，不额外计数。原始版本号不变，已部署数据库不会重复执行，新库直接创建完整结构。

## comments 上的 14 个 Trigger

定义：[创建 comments](../db/migrations/20260908100000_create_comments.cr)。计数由 [counter_helpers.cr](../db/migrations/helpers/counter_helpers.cr) 展开生成。

### 直接子评论数：4 个

方向：`comments -> comments.children_count`，通过来源评论的 `parent_id` 找到直接父评论；没有父评论则不更新。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 1 | `trigger_increment_comments_comments_children_count` | AFTER INSERT；`soft_deleted_at` 为 NULL | `increment_comments_comments_children_count` |
| 2 | `trigger_decrement_comments_comments_children_count` | AFTER DELETE（物理删除）；删除前 `soft_deleted_at` 为 NULL | `decrement_comments_comments_children_count` |
| 3 | `trigger_soft_delete_comments_comments_children_count` | AFTER UPDATE OF `soft_deleted_at`；NULL → 非 NULL | `decrement_comments_comments_children_count` |
| 4 | `trigger_restore_comments_comments_children_count` | AFTER UPDATE OF `soft_deleted_at`；非 NULL → NULL | `increment_comments_comments_children_count` |

### 全部后代评论数：4 个

方向：`comments -> comments.descendants_count`，通过 `root_id` 找到根评论；没有根评论则不更新。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 5 | `trigger_increment_comments_comments_descendants_count` | AFTER INSERT；`soft_deleted_at` 为 NULL | `increment_comments_comments_descendants_count` |
| 6 | `trigger_decrement_comments_comments_descendants_count` | AFTER DELETE（物理删除）；删除前 `soft_deleted_at` 为 NULL | `decrement_comments_comments_descendants_count` |
| 7 | `trigger_soft_delete_comments_comments_descendants_count` | AFTER UPDATE OF `soft_deleted_at`；NULL → 非 NULL | `decrement_comments_comments_descendants_count` |
| 8 | `trigger_restore_comments_comments_descendants_count` | AFTER UPDATE OF `soft_deleted_at`；非 NULL → NULL | `increment_comments_comments_descendants_count` |

### 评论区的根评论数：4 个

方向：`comments -> comment_sections.root_comments_count`，通过 `comment_section_id` 找到评论区。

下面四个 trigger 调用的函数还检查 `parent_id IS NULL`，所以子回复不参与这个计数。撤回不改变 `soft_deleted_at`，不影响计数；物理删除已经软删除的记录也不会重复扣减。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 9 | `trigger_increment_comments_comment_sections_root_comments_count` | AFTER INSERT；`soft_deleted_at` 为 NULL | `increment_comments_comment_sections_root_comments_count` |
| 10 | `trigger_decrement_comments_comment_sections_root_comments_count` | AFTER DELETE（物理删除）；删除前 `soft_deleted_at` 为 NULL | `decrement_comments_comment_sections_root_comments_count` |
| 11 | `trigger_soft_delete_comments_comment_sections_root_comments_count` | AFTER UPDATE OF `soft_deleted_at`；NULL → 非 NULL | `decrement_comments_comment_sections_root_comments_count` |
| 12 | `trigger_restore_comments_comment_sections_root_comments_count` | AFTER UPDATE OF `soft_deleted_at`；非 NULL → NULL | `increment_comments_comment_sections_root_comments_count` |

### 楼层与主题活动信息：2 个

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 13 | `assign_comment_floor_before_insert` | BEFORE INSERT | `assign_comment_floor` |
| 14 | `record_topic_reply_after_insert` | AFTER INSERT | `record_topic_reply` |

`assign_comment_floor`：

- 新增根评论：原子递增 `comment_sections.floor_counter`，将结果赋给当前新评论的 `NEW.floor`。
- 新增子评论：原子递增根评论的 `comments.floor_counter`，将结果赋给当前新评论的 `NEW.floor`。
- 删除、撤回或恢复不重新分配楼层，也不回退楼层计数。

`record_topic_reply`：

- 根据新评论的 `comment_section_id` 找到所属主题；文档评论不更新主题。
- `topics.replies_count` 加一。
- 将当前新评论的 ID、作者、创建时间写入 `last_reply_id`、`last_reply_user_id`、`last_active_at`。
- 根评论和子回复都会触发；不修改主题的 `updated_at`。

注意：这里的主题活动 trigger **只处理 INSERT**。评论软删除、恢复以及级联删除后的主题活动信息，由 Crystal 的 `TopicActivity.refresh` 重算，见后面的“不是 Trigger 的维护逻辑”。

## topics 上的 14 个 Trigger

主题计数定义：[创建 topics](../db/migrations/20260908090000_create_topics.cr)。评论区同步定义：[创建 comment_sections](../db/migrations/20260908095000_create_comment_sections.cr)。

### Space 的主题数：4 个

方向：`topics -> spaces.topics_count`，通过 `space_id` 找到 Space。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 15 | `trigger_increment_topics_spaces_topics_count` | AFTER INSERT；`soft_deleted_at` 为 NULL | `increment_topics_spaces_topics_count` |
| 16 | `trigger_decrement_topics_spaces_topics_count` | AFTER DELETE（物理删除）；删除前 `soft_deleted_at` 为 NULL | `decrement_topics_spaces_topics_count` |
| 17 | `trigger_soft_delete_topics_spaces_topics_count` | AFTER UPDATE OF `soft_deleted_at`；NULL → 非 NULL | `decrement_topics_spaces_topics_count` |
| 18 | `trigger_restore_topics_spaces_topics_count` | AFTER UPDATE OF `soft_deleted_at`；非 NULL → NULL | `increment_topics_spaces_topics_count` |

### Node 的主题数：4 个

方向：`topics -> nodes.topics_count`，通过 `node_id` 找到 Node。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 19 | `trigger_increment_topics_nodes_topics_count` | AFTER INSERT；`soft_deleted_at` 为 NULL | `increment_topics_nodes_topics_count` |
| 20 | `trigger_decrement_topics_nodes_topics_count` | AFTER DELETE（物理删除）；删除前 `soft_deleted_at` 为 NULL | `decrement_topics_nodes_topics_count` |
| 21 | `trigger_soft_delete_topics_nodes_topics_count` | AFTER UPDATE OF `soft_deleted_at`；NULL → 非 NULL | `decrement_topics_nodes_topics_count` |
| 22 | `trigger_restore_topics_nodes_topics_count` | AFTER UPDATE OF `soft_deleted_at`；非 NULL → NULL | `increment_topics_nodes_topics_count` |

### 作者的主题数：4 个

方向：`topics -> users.topics_count`，通过 `user_id` 找到作者。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 23 | `trigger_increment_topics_users_topics_count` | AFTER INSERT；`soft_deleted_at` 为 NULL | `increment_topics_users_topics_count` |
| 24 | `trigger_decrement_topics_users_topics_count` | AFTER DELETE（物理删除）；删除前 `soft_deleted_at` 为 NULL | `decrement_topics_users_topics_count` |
| 25 | `trigger_soft_delete_topics_users_topics_count` | AFTER UPDATE OF `soft_deleted_at`；NULL → 非 NULL | `decrement_topics_users_topics_count` |
| 26 | `trigger_restore_topics_users_topics_count` | AFTER UPDATE OF `soft_deleted_at`；非 NULL → NULL | `increment_topics_users_topics_count` |

这三组计数只统计未软删除主题。helper 不负责修改外键后的计数迁移；当前移动主题节点时，由 `UpdateTopic#update_node_topic_counts` 调整原节点和新节点，批量迁移由 `DeleteNode` 自己维护节点计数。

### 评论区缓存同步：2 个

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 27 | `sync_topics_comment_sections_target_available_after_update` | AFTER UPDATE；删除状态判断结果变化 | `sync_topics_comment_sections_target_available` |
| 28 | `sync_topics_comment_sections_source_title_after_update` | AFTER UPDATE；title 变化 | `sync_topics_comment_sections_source_title` |

可访问状态：根据 `NEW.soft_deleted_at IS NULL` 更新对应评论区的 `target_available`。主题软删除时变为 false，恢复时变为 true；关闭主题不影响这个字段。

可访问状态和来源标题均由 `add_column_sync` 创建。可访问状态传入 `source_condition: "IS NULL"`，同步判断结果；标题省略该参数，直接同步原值。函数名统一使用 `sync_来源表_目标表_目标字段`，trigger 在其后追加 `_after_update`。

来源标题：将变化后的 `NEW.title` 同步到对应评论区的 `source_title`，由 [column_sync_helpers.cr](../db/migrations/helpers/column_sync_helpers.cr) 的 `add_column_sync` 创建；目标已经是新值的行不再写入。

两者都不修改评论区 `updated_at`。新增主题时，`CreateTopic` 创建评论区并填写初值，不依赖这两个 UPDATE trigger 初始化。

## docs 上的 1 个 Trigger

定义：[创建 comment_sections](../db/migrations/20260908095000_create_comment_sections.cr)。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 29 | `sync_docs_comment_sections_target_available_after_update` | AFTER UPDATE；正文是否为 NULL 的判断结果变化 | `sync_docs_comment_sections_target_available` |

方向：`docs -> comment_sections.target_available`。

- `content` 为 NULL：文档来源不可访问。
- `content` 为非 NULL：文档来源可访问，空字符串也属于这一类。
- 只有上述判断结果变化时才更新评论区，普通的非空正文修改不会重写可访问状态。
- 新文档的评论区由 `SaveDoc` 创建并填写初值。
- 文档来源标题来自导航 YAML，**没有 docs 标题同步 trigger**，由 Crystal 初始化及同步任务维护。

此 trigger 同样由 `add_column_sync` 创建，传入 `source_condition: "IS NOT NULL"`；比较的是正文是否存在，不是正文文本是否变化。

## notifications 上的 6 个 Trigger

定义：[创建 notifications](../db/migrations/20261004120000_create_notifications.cr)。

### 通知总数：2 个

方向：`notifications -> users.notifications_count`，通过 `user_id` 找到收件人。新增加一，物理删除减一。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 30 | `trigger_increment_notifications_users_notifications_count` | AFTER INSERT | `increment_notifications_users_notifications_count` |
| 31 | `trigger_decrement_notifications_users_notifications_count` | AFTER DELETE（物理删除） | `decrement_notifications_users_notifications_count` |

### 未读通知数：4 个

方向：`notifications -> users.unread_notifications_count`，同样通过 `user_id` 找收件人。

| # | Trigger | 事件与条件 | Function |
|---|---|---|---|
| 32 | `trigger_increment_notifications_users_unread_notifications_count` | AFTER INSERT；`read_at` 为 NULL | `increment_notifications_users_unread_notifications_count` |
| 33 | `trigger_decrement_notifications_users_unread_notifications_count` | AFTER DELETE（物理删除）；删除前 `read_at` 为 NULL | `decrement_notifications_users_unread_notifications_count` |
| 34 | `trigger_soft_delete_notifications_users_unread_notifications_count` | AFTER UPDATE OF `read_at`；NULL → 非 NULL | `decrement_notifications_users_unread_notifications_count` |
| 35 | `trigger_restore_notifications_users_unread_notifications_count` | AFTER UPDATE OF `read_at`；非 NULL → NULL | `increment_notifications_users_unread_notifications_count` |

这里 helper 的“软删除／恢复”事件实际监听的是 `read_at`：

- 新增未读通知：加一。
- 未读 → 已读：减一。
- 已读 → 未读：加一。
- 物理删除未读通知：减一；删除已读通知不减未读数。

## 名称截断

上表使用 migration 生成的完整名称。PostgreSQL 默认标识符最长 63 字节，超过部分会截断；本项目这些名称都是 ASCII，可以直接按字符数计算。[PostgreSQL 标识符规则](https://www.postgresql.org/docs/current/sql-syntax-lexical.html#SQL-SYNTAX-IDENTIFIERS)

目前有 4 个名称超过这个限制；在默认 PostgreSQL 构建中，数据库保存的名称如下。它们仍各算一个 trigger：

| migration 中的名称 | 数据库中的名称 |
|---|---|
| `trigger_soft_delete_comments_comment_sections_root_comments_count` | `trigger_soft_delete_comments_comment_sections_root_comments_cou` |
| `trigger_increment_notifications_users_unread_notifications_count` | `trigger_increment_notifications_users_unread_notifications_coun` |
| `trigger_decrement_notifications_users_unread_notifications_count` | `trigger_decrement_notifications_users_unread_notifications_coun` |
| `trigger_soft_delete_notifications_users_unread_notifications_count` | `trigger_soft_delete_notifications_users_unread_notifications_co` |

## 不是 Trigger 的维护逻辑

| 缓存／行为 | 实际维护方式 |
|---|---|
| 评论软删除／恢复后的主题回复数和最后回复信息 | `Comment::SaveOperation`、级联删除流程调用 `TopicActivity.refresh` 重算 |
| 文档评论区的 `source_title` | `SaveDoc` 创建时填入导航标题或路径；`db.sync_doc_content` 更新导航标题缓存 |
| 新评论区的 `target_available` 和来源标题初值 | `CreateTopic`／`SaveDoc` 显式填写 |
| 评论、主题、文档的 `reaction_counts` | `ToggleReaction` 及对应保存 Operation 在事务中维护 |
| 三种内容的 `score` | 根据 `reaction_counts` 计算的数据库生成列，不是 trigger |
| `content_html`、提及、引用和通知投递 | Crystal 的 `ContentSave`、保存回调和相关工具 |
| 主题／文档阅读数 | `ViewCounting` 去重后直接执行原子 UPDATE |
| `users.login_name_lower` | 数据库生成列，不是 trigger |

`TopicActivity.refresh` 更新 `replies_count`、`last_reply_id`、`last_reply_user_id`、`last_active_at`；没有回复时活跃时间恢复为主题创建时间。直接 SQL 删除／恢复评论不会执行 Crystal 保存回调，不能假定上述主题缓存也会自动重算。需要修复时使用 `db.fix.topic_activity`。

`db.fix.comment_section_availability` 是主动重建缓存的 task，不是 trigger。它与自动同步分别承担“修复已有数据”和“维持后续变化”。

## 一次发布评论的连锁更新

以发布主题下的顶级评论为例：

```text
INSERT comments
  -> BEFORE INSERT：评论区 floor_counter +1，填写 NEW.floor
  -> AFTER INSERT：评论区 root_comments_count +1
  -> AFTER INSERT：主题 replies_count +1，记录最后回复和活跃时间
  -> 主题 UPDATE trigger 也会被调用，但标题和删除状态均未改变，不会再写评论区
```

这是按业务依赖说明，并不是所有 AFTER trigger 的执行顺序清单。子回复不增加评论区的根评论数，而是维护父评论、根评论的对应计数。

主题标题编辑、删除／恢复等会同时写主题和评论区的流程，采用“先锁评论区，再锁主题”的约定。标题同步 trigger 后续再写评论区时，同一事务已经持有该锁，不会等待自己。

## 查询数据库实际安装的 Trigger

下面是只读 SQL，列出当前 schema 中所有非内部 trigger；未在编写本清单时执行：

```sql
SELECT c.relname AS trigger_table,
       t.tgname AS trigger_name,
       p.proname AS function_name,
       pg_get_triggerdef(t.oid, true) AS definition
FROM pg_trigger AS t
JOIN pg_class AS c ON c.oid = t.tgrelid
JOIN pg_namespace AS n ON n.oid = c.relnamespace
JOIN pg_proc AS p ON p.oid = t.tgfoid
WHERE NOT t.tgisinternal
  AND n.nspname = current_schema()
ORDER BY trigger_table, trigger_name;
```

旧数据库不会因为改写历史 migration 就自动更新 trigger。升级尚未完成、存在旧定义或额外扩展时，实际数量／名称可能与这份源码清单不同，应按查询结果核对。

