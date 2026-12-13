# 缩短 Trigger 名称：对话记录

用户：

> 缩短过长的 trigger 名称 做这个，避免被截断.

助手开始前说明：

> 我先核对名称生成 helper、现有 migration 和清单，选一个统一的短命名规则。会同时考虑新库创建和已部署库的改名，保留现有 migration 版本号；不运行测试，也不输出 spec diff。

核对后的方案：

> 我会把计数 trigger 的前缀统一从 `trigger_` 缩成 `trg_`，函数名不变。这样仍能区分 trigger 和 function，当前最长名称会从 66 字节降到 62 字节。另加一份只改名称的 migration，处理已部署库；新库则直接生成短名称。

实现过程说明：

> 改名逻辑已写好：它按旧库实际存储的名称查找，补回此前被截掉的后缀；新库已有短名称时不会重复创建。回滚后旧名称也能被清理。helper 另加了长度检查，未来名称超过 63 字节会明确报错，避免再次静默截断。

## 实现边界

- `Db::CounterHelpers` 创建的 30 个计数 trigger 统一使用 `trg_` 前缀；四个过长名称不再依赖 PostgreSQL 截断，其他计数 trigger 同步采用相同规则。
- Trigger function 的名称、SQL 正文、事件和条件不变，不改变增减计数的业务规则。
- `20261213120000_shorten_counter_trigger_names.cr` 对已存在的旧名称执行 `ALTER TRIGGER ... RENAME TO ...`；原始 migration 版本号不变，新库直接生成短名称，改名步骤不重复创建 trigger。
- 四个旧长名称按数据库实际保存的前 63 字节查找，新名称保留完整字段后缀。回滚使用相同旧名称；删除 helper 同时兼容新旧命名，保证回滚链可以继续执行。
- 超过长度上限的未来计数名称在生成 SQL 前报错，避免无意中生成被截断或可能碰撞的名称。
- 增加新库名称、旧库改名、回滚、trigger/function OID 保持、计数行为和超长拒绝的回归断言；不运行测试，也不执行 migration。

完整名称清单及部署说明见 [数据库触发器清单](数据库触发器清单.md#trigger-命名与升级)。

用户：

> 继续

助手：

> 主体修改已完成，我继续核对改名和回滚路径，以及源码编译结果。你正在修改的 `docs/forum_feature_review.md` 我会保留不动，只检查本次涉及的文件；仍不运行测试或执行 migration。

## 检查结果

- 默认重载规则及开启 `preview_overload_order` 的全套 spec 源码编译检查通过，没有执行测试用例。
- 本次涉及文件的 Crystal 格式和 diff 检查通过；没有处理用户正在修改的 review 文档。
- 静态核对清单中全部 35 个 trigger 名称：30 个计数 trigger 使用新前缀，最长 62 字节，没有超过限制的名称。
- 没有执行 migration，没有修改开发或线上数据库，没有加入 index 或提交。

## 提交

用户：

> 提交 commit

助手：

> 我会只提交这次 trigger 改名的代码、migration、测试和文档，不包含你修改的 `docs/forum_feature_review.md` 或其他无关文件。

暂存区中的 review 文档保留原有暂存状态，本次使用指定路径提交五个相关文件；不重新运行测试或执行 migration。
