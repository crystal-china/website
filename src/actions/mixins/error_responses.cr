module ErrorResponses
  # 处理非 htmx 整页 GET 显示错误页
  private def error_response(*, status : Int32) : Lucky::Response
    # 不是 GET，或者不是请求 HTML，保持原来的空响应
    return head status unless context.request.method == "GET" && html?
    # htmx 自己单独处理，跳过
    return head status if context.request.headers["HX-Request"]? || context.request.headers["HX-Request-Type"]?

    message = case status
              when 400
                r("errors.show.invalid_params").t
              when 403
                r("errors.show.forbidden").t
              when 404
                r("errors.show.not_found").t
              else
                r("errors.show.default_error").t
              end

    page = Errors::ShowPage.new(context: context, message: message, status_code: status)

    # 这里没有直接使用常规  html_with_status 方法，因为它还会自动读取 Action 的 expose，例如 current_user 等。
    # 错误可能发生在登录检查之前，这时候不应该为了显示错误页，再去读取当前用户或查询节点
    Lucky::TextResponse.new(
      context,
      html_content_type,
      page.perform_render,
      status: status,
      enable_cookies: enable_cookies?
    )
  end
end
