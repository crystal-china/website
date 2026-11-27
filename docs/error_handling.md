# 异常与 HTTP 状态码

本项目由 `Errors::Show` 统一处理异常：

- `find` / `first` 找不到记录，抛 `Avram::RecordNotFoundError`，返回 **404**。
- 路由不存在，抛 `Lucky::RouteNotFoundError`，返回 **404**。
- 其他未专门处理的异常，返回 **500**。

实现见 [src/actions/errors/show.cr](../src/actions/errors/show.cr)。
