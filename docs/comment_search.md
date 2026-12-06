# 前台评论搜索

此前后台评论列表、回收站已经可以搜索评论正文，使用 `ILIKE`；缺少的是前台顶部搜索。现在扩展现有前台搜索，不改造或重复实现后台搜索。

## 范围与展示

- 社区搜索：主题标题与正文，以及主题下的评论。
- 文档搜索：文档正文，以及文档下的评论。
- 评论结果显示所属主题标题或文档标题／路径，点击 `/comments/:id` 定位到具体评论，不只打开正文顶端。
- 正文结果和评论结果分组，各组最多 `App::DEFAULT_PER_PAGE` 条，当前各 20 条，合计最多 40 条。两组独立按相关度排序，不跨不同索引比较分数，也不让正文结果挤掉全部评论结果。
- 某组达到上限时提示“每组最多显示 20 条结果，可缩小关键词范围查找”，不声称数据库一定还有更多命中。不增加完整搜索分页页。

## 查询和安全

评论查询复用 `CommentQuery.publicly_visible_comments`／`publicly_visible_topic_comments`，再排除已撤回评论。评论自身删除、所属主题删除、文档内容不可访问时不出现在结果中；可见性条件在结果限制之前执行。

使用新增的 `comments_content_pgroonga_index`，只索引未软删除评论。关键词作为绑定参数传入，匹配与高亮摘要复用同一个参数。文档、主题和评论共用 `search_sql`，各自执行一次查询。

评论结果直接读取 `comment_sections.source_title`，只关联评论区，不再为来源标题关联 `topics`、`docs`。主题创建时填入缓存，改标题时由数据库 trigger 同步；文档创建时填入导航标题，未配置导航时使用路径。修改导航后执行 `db.sync_doc_content`，即使正文未变也会更新标题缓存。

输入统一至少两个字符，按 Crystal `String#size` 判断，不再按字节数区别对待中英文。仍保留停止输入 500 毫秒后查询、取消旧请求的行为。前台搜索仍要求登录，本轮没有开放匿名搜索。

搜索索引已合并进原始 `CreateComments` migration，来源标题字段及同步 trigger 已合并进原始 `CreateCommentSections` migration，版本号不变。新库执行 `db.migrate` 后，再按正常部署流程初始化数据并执行 `db.sync_doc_content`；已完成本次部署的数据库不会重复执行原始 migration，无需再次回填。生产构建仍需 `bun run prod`。

相关代码：`src/actions/htmx/search.cr`、`src/components/search/results.cr`、`db/migrations/20260908100000_create_comments.cr`、`db/migrations/20260908095000_create_comment_sections.cr`。需求及本轮对话见 [过程记录](forum_improvements_conversation.md)。
