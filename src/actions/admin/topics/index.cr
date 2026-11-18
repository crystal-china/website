# 后台按关键词、作者和节点查找未删除主题，提供查看、编辑和删除入口。
class Admin::Topics::Index < AdminAction
  include Lucky::Paginator::BackendHelpers

  param q : String = ""
  param login_name : String = ""
  param node_id : Int64?

  get "/admin/topics" do
    keyword = q.strip
    author_login_name = login_name.strip
    selected_node_id = node_id
    query = TopicQuery.new.id.desc_order.preload_user.preload_node

    unless keyword.empty?
      pattern = "%#{SqlLike.escape(keyword)}%"

      query = query.where(
        "(topics.title ILIKE ? OR topics.content ILIKE ?)",
        pattern,
        pattern
      )
    end

    query = query.join_user(UserQuery.new.with_login_name(author_login_name)) if author_login_name.present?
    query = query.node_id(selected_node_id) if selected_node_id
    pages, topics = paginate(query, per_page: App::DEFAULT_PER_PAGE)

    html(
      Admin::Topics::IndexPage,
      topics: topics.results,
      nodes: NodeQuery.new.sorted.results,
      pages: pages,
      keyword: keyword,
      login_name: author_login_name,
      node_id: selected_node_id
    )
  end
end
