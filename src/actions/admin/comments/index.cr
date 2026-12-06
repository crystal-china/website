# 后台查找当前可访问的评论，只提供查看和定位；管理操作仍在原评论区进行。
class Admin::Comments::Index < AdminAction
  include Lucky::Paginator::BackendHelpers

  param q : String = ""
  param login_name : String = ""

  get "/admin/comments" do
    keyword = q.strip
    author_login_name = login_name.strip
    query = CommentQuery.new
      .publicly_visible_comments
      .id.desc_order
      .preload_user
      .preload_comment_section(&.preload_topic.preload_doc)

    # 原来的 ILIKE 可能被 PostgreSQL 选择用 PGroonga 索引执行，不是每次都会使用。
    # 改成 strpos(lower(content), lower(?)) > 0 后，现有的 PGroonga 内容索引无法用于这个条件
    # 因此直接检查正文，保证字面子串匹配。
    query = query.where("strpos(lower(comments.content), lower(?)) > 0", keyword) if keyword.present?
    query = query.join_user(UserQuery.new.with_login_name(author_login_name)) if author_login_name.present?
    pages, comments = paginate(query, per_page: App::DEFAULT_PER_PAGE)

    html(
      Admin::Comments::IndexPage,
      comments: comments.results,
      pages: pages,
      keyword: keyword,
      login_name: author_login_name
    )
  end
end
