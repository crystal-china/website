 的实际实现，重点检查收藏、频率限制、搜索、内容管理和编辑冲突。
 
目前比较明显的缺口不是评论、通知或后台管理，这些已经具备；更值得看的是发帖防刷、收藏、以及编辑冲突提示。。

| `feature/redis_online_user` 的 Redis 在线名单 | 已有替代实现。当前单进程内存方案可以继续使用，不把它算成必须补齐的产品能力。 |

## 优先考虑的新能力

| 顺序 | 功能 | 当前缺口与具体用途 | 建议的最小版本 | 复杂度 |
| --- | --- | --- | --- | --- |
| 1 | 基础防刷／频率限制 | 注册验证码已有，但未找到应用或仓库 Nginx 配置中的发帖、评论、登录／找回密码等限流。正常登录用户也可能连续提交大量内容。 | 先保护发帖和评论，再按接口补登录／找回密码与上传；按用户或 IP 选择合适的限制对象，超限给明确提示。单进程先用现有内存缓存，不为此强制引入 Redis；多进程时再讨论共享状态。 | 中，分入口逐步做 |
| 2 | 收藏／稍后阅读 | 关注会带来通知，不能代替单纯保存一篇好文章。当前没有独立收藏表和个人收藏列表。 | 收藏主题、取消收藏、个人收藏分页。不发通知，不做提醒时间，不引入定时任务。 | 小到中 |
| 6 | 精华／精选 | 置顶解决临时曝光，不等于长期整理优质内容。当前没有精华标记和精华入口。 | 管理员标记／取消、一个精华筛选页。与置顶独立，不做推荐算法。 | 小到中 |
| 7 | 简单举报入口 | 目前管理员有内容管理能力，但普通用户没有直接把问题内容交给管理员的入口。 | 举报主题或评论、填写原因、后台待处理／已处理。先不做自动隐藏、信任积分、自动封禁和复杂工单。 | 中 |
| 8 | 已解决／采纳回答 | 技术问答缺少结论标识，读者需要翻完整段讨论寻找最终答案。当前关闭主题不等于问题已解决。 | 只对需要的问答节点开放；作者或管理员采纳一条可见评论，显示“已解决”和答案跳转。删除、撤回答案后的处理必须一起设计。 | 中 |

最建议先处理 1；轻量产品能力可以在 2、4、5 中选择。3 对内容积累后的可检索性很重要，但比增加一个筛选按钮明显更重。7 在有实际举报需求时再排，不必为了后台齐全先做一整套审核系统。

## 值得打磨的细节

| 顺序 | 细节 | 当前状态／真实场景 | 建议边界 | 复杂度 |
| --- | --- | --- | --- | --- |
| 1 | 编辑冲突提示 | 历史版本能保存修改痕迹，但不等于防止覆盖：两个人都打开旧正文，后保存的人仍可能覆盖先保存的人。当前更新入口未提交预期版本或原正文校验。 | 提交时检查编辑基点，冲突就保留输入并提示，不自动合并。即使只提示并拒绝覆盖，也比引入 diff 合并器简单。 | 中 |
| 5 | 移动端／键盘验收 | 主题头部、图标、侧栏、历史菜单和投票等组合已经变多。源码中有响应式样式，但本轮没有实测，不能凭推测认定哪里坏了。 | 单独做一轮窄屏、长标题、长昵称、Tab／Escape、弹窗焦点、浏览器返回位置的人工验收，发现问题再逐个修。 | 以实测结果为准 |
| 6 | 管理操作留痕 | 账户事件和正文版本已有。关闭、置顶、移动节点不属于正文编辑，不应塞入正文历史；目前未见统一的内容管理事件流水。 | 有追溯需要时只记录谁、何时、对哪个内容做了什么，不与用户账户记录混成一张大而全的审计表。 | 中 |

这里 1 是数据覆盖风险，不是“历史没保存”的 bug。其余多为体验提升或待实测项目，不应在未观察到问题前大改。

## 现阶段不建议照搬

- 完整信任等级、积分、徽章体系：规则和运营成本高，当前角色体系已经足够。
- 私信／实时聊天：增加另一套通信、举报和通知体系，并非论坛起步必需。
- 把当前分页全部改成无限滚动：之前已明确偏好分页，没必要为了像 Discourse 改回去。
- 实时消息推送、在线状态强制迁 Redis：单进程当前没有必须引入的理由。
- 邮件回复、邮件摘要、浏览器推送：需要投递、退订、频率、失败重试等完整设计，不是开一个开关。
- 自动链接卡片／外站预览：涉及外部请求、安全边界、超时和缓存，不适合为了好看轻率加入。
- 全站标签系统、私密分区、大型批量管理：先观察节点是否真的不够用、是否真有对应管理需求。
- 编辑历史 diff、恢复旧版本、历史保留上限：用户本轮明确先不需要，不重新加回待办逼着做。

## 对照依据

以下路径均是本次实际查阅的本地源码，可用于复核，不代表外部项目每个功能都值得移植：

| 内容 | 本项目／对照源码 |
| --- | --- |
| 本项目搜索范围、结果上限、输入门槛 | `src/actions/htmx/search.cr`；`src/components/search/dialog.cr` |
| 本地草稿与评论草稿隔离 | `src/js/drafts.js`；`src/components/comments/form.cr` |
| 编辑入口与版本保存 | `src/operations/topics/update_topic.cr`；`src/operations/comments/edit_comment.cr`；`src/utils/content_revisions.cr` |
| OAuth 邮箱使用 | `src/actions/sign_ups/oauth/callback.cr`；独立分支 `feature/oauth_verify` |
| Homeland 收藏 | `homeland/app/models/user/topic_actions.rb`；`homeland/app/controllers/topics/list_actions.rb` |
| Homeland 发帖限制 | `homeland/app/models/topic/rate_limit.rb`；`homeland/config/initializers/rack-attack.rb` |
| Homeland 未回复、热门、精华 | `homeland/app/models/topic.rb`；`homeland/app/models/topic/actions.rb`；`homeland/app/controllers/topics/list_actions.rb` |
| Homeland 屏蔽用户／节点 | `homeland/app/models/user/blockable.rb`；`homeland/app/controllers/topics/list_actions.rb` |
| Discourse 收藏 | `discourse/app/models/bookmark.rb` |
| Discourse 编辑冲突 | `discourse/app/controllers/posts_controller.rb` 的 `original_text` 检查；`discourse/lib/post_revisor.rb` 的 `expected_raw` 行锁检查 |
| Discourse 举报／审核 | `discourse/app/models/flag.rb`；`discourse/app/models/reviewable_flagged_post.rb` |
| Discourse 通知级别 | `discourse/app/models/topic_user.rb` |
| Discourse 全文搜索 | `discourse/lib/search.rb` |
| Discourse 已解决扩展 | `discourse/plugins/discourse-solved/`，属于插件能力，不是简单加一个主题状态就全部完成 |

## 推荐推进顺序

1. 先完成当前投票的用户运行验收
3. 单独讨论基础频率限制与收藏，按功能分支逐项实施。
4. 多人共同编辑变多时补编辑冲突提示。
5. 精华、采纳、举报、静音按真实使用需求逐步增加，不同时做。

