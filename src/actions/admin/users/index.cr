# 后台查找用户，提供现有个人资料编辑页和账户记录的入口。
class Admin::Users::Index < AdminAction
  include Lucky::Paginator::BackendHelpers

  param q : String = ""

  get "/admin/users" do
    keyword = q.strip
    query = UserQuery.new.id.desc_order

    unless keyword.empty?
      escaped_keyword = SqlLike.escape(keyword)
      escaped_login_name_keyword = SqlLike.escape(keyword.lchop("@"))
      pattern = "%#{escaped_keyword}%"
      login_name_pattern = "%#{escaped_login_name_keyword}%"

      query = query.where(
        "(users.login_name ILIKE ? OR users.nickname ILIKE ? OR users.email ILIKE ?)",
        login_name_pattern,
        pattern,
        pattern
      )
    end

    pages, users = paginate(query, per_page: App::DEFAULT_PER_PAGE)

    html(
      Admin::Users::IndexPage,
      users: users.results,
      pages: pages,
      keyword: keyword
    )
  end
end
