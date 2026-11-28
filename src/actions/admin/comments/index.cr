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

    query = query.where("comments.content ILIKE ?", "%#{SqlLike.escape(keyword)}%") if keyword.present?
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
