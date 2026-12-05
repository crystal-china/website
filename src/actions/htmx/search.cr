# 数据库生成高亮摘要

#   关键代码：

#   COALESCE(
#     (pgroonga_snippet_html(
#       content,
#       pgroonga_query_extract_keywords(pgroonga_query_escape($1::text)),
#       120
#     ))[1],
#     ''
#   )

#   例如正文：

#   本文介绍如何使用 Crystal 连接 PostgreSQL 数据库。

#   用户搜索 PostgreSQL，PGroonga 截取关键词附近的文字，并生成：

#   使用 Crystal 连接 <span class="keyword">PostgreSQL</span> 数据库。

#   其中 120 控制摘要宽度，[1] 取返回的第一段摘要；没有摘要时，COALESCE 返回空字符串。原文里的 HTML
#   特殊字符会被转义，仅关键词额外包上高亮标签。PGroonga 文档

#   这里不是把 Markdown 正文重新渲染成 HTML，而是生成带高亮标签的文本摘要。

#   ### 2. Crystal 输出这段 HTML

#   位置：result.cr (src/components/search/result.cr:11)：

#   para class: "search-snippet ..." do
#     raw snippet
#   end

#   raw 保留数据库生成的 <span> 标签，否则标签会被当作普通文字显示。

#   ### 3. CSS 给关键词上色

#   位置：search.css (src/css/components/search.css:1)：

#   .search-snippet .keyword {
#     background: #fef08a;
#     color: #1f2937;
#     border-radius: 0.15rem;
#   }

#   因此完整流程是：

#   PGroonga 匹配正文 → PGroonga 生成高亮摘要 HTML → Crystal 用 raw 输出 → CSS 显示黄色背景。

# select 的这段代码：

#  COALESCE((pgroonga_snippet_html(...))[1], '')

#  三个部分分别来自：

#  • pgroonga_snippet_html：PGroonga 插件提供的函数。
#  • [1]：PostgreSQL 的数组取值语法。注意：PostgreSQL 数组这里从 1 开始，不是从 0 开始。
#  • COALESCE：PostgreSQL 原生支持的 SQL 表达式。

#  只有生成高亮摘要的函数是插件提供的，其他都是数据库本来的能力。

class Htmx::Search < BrowserAction
  param q : String?
  param scope : String?

  get "/htmx/search" do
    return head 400 unless scope == "docs" || scope == "topics"

    q = self.q.to_s.strip

    if q.size < 2
      return component(
        ::Search::Results,
        matches: [] of NamedTuple(title: String, url: String, snippet: String),
        q: q,
        too_short: !q.empty?,
      )
    end

    matches = scope == "docs" ? search_docs(q) : search_topics(q)
    comment_matches = search_comments(q: q, scope: scope.not_nil!)

    # 传入两个 matches, 评论搜索结果和 （文档/主题）分开显示。
    component(
      ::Search::Results,
      matches: matches,
      comment_matches: comment_matches,
      q: q,
    )
  end

  private def search_docs(q : String) : Array(NamedTuple(title: String, url: String, snippet: String))
    DocNavigation.load
    pages_by_path = DocNavigation.pages_by_path
    docs = DocQuery.new
      .order_by("pgroonga_score(docs.tableoid, docs.ctid)", :desc)
      .path_index.asc_order

    sql = search_sql(
      #  docs.query 取得内部的 Avram::QueryBuilder，把这个构造器交给公共方法
      query: docs.query,
      columns: "path_index",
      content: "content"
    )

    AppDatabase.query_all(sql, args: docs.query.args + [q]) do |rs|
      path, snippet = rs.read(String, String)

      {
        title:   pages_by_path[path]?.try(&.title) || path.split('/').last,
        url:     path,
        snippet: snippet,
      }
    end
  end

  private def search_topics(q : String) : Array(NamedTuple(title: String, url: String, snippet: String))
    topics = TopicQuery.new
      .order_by("pgroonga_score(topics.tableoid, topics.ctid)", :desc)
      .id.desc_order

    # 与表达式索引一致，允许关键词分别出现在标题和正文中。
    sql = search_sql(
      query: topics.query,
      columns: "id, title",
      content: "title || ' ' || content"
    )

    AppDatabase.query_all(sql, args: topics.query.args + [q]) do |rs|
      id, title, snippet = rs.read(
        Int64,
        String,
        String
      )

      {
        title:   title,
        url:     Forum::Show.with(id: id).path,
        snippet: snippet,
      }
    end
  end

  # 搜索当前范围内可见、未撤回的评论，结果链接定位到具体评论。
  private def search_comments(*, q : String, scope : String) : Array(NamedTuple(title: String, url: String, snippet: String))
    comments = CommentQuery.new.withdrawn(false)
    comments =
      if scope == "topics"
        comments.publicly_visible_topic_comments
      else
        comments.publicly_visible_comments.join_comment_section(CommentSectionQuery.new.doc_id.is_not_nil)
      end

    comments = comments.join_comment_section(CommentSectionQuery.new.left_join_topic.left_join_doc)
      .order_by("pgroonga_score(comments.tableoid, comments.ctid)", :desc)
      .id.desc_order

    sql = search_sql(
      query: comments.query,
      columns: "comments.id, topics.title, docs.path_index",
      content: "comments.content"
    )

    AppDatabase.query_all(sql, args: comments.query.args + [q]) do |rs|
      id, topic_title, doc_path, snippet = rs.read(Int64, String?, String?, String)
      source_title = topic_title || DocNavigation.pages_by_path[doc_path.to_s]?.try(&.title) || doc_path.to_s

      {
        title:   r("search.results.comment_in").t(title: source_title),
        url:     ::Comments::Show.with(id: id).path,
        snippet: snippet,
      }
    end
  end

  # 保留 Avram 构造的查询；用户搜索词作为最后一个绑定参数传入。
  private def search_sql(
    *,
    query : Avram::QueryBuilder,
    columns : String,
    content : String,
  ) : String
    search_parameter = "$#{query.args.size + 1}"
    snippet = "COALESCE((pgroonga_snippet_html(#{content}, pgroonga_query_extract_keywords(pgroonga_query_escape(#{search_parameter}::text)), 120))[1], '')"

    query.clone
      .select("#{columns}, #{snippet}")
      .where(Avram::Where::Raw.new("(#{content}) &@~ pgroonga_query_escape(#{search_parameter}::text)"))
      .limit(App::DEFAULT_PER_PAGE)
      .statement
  end
end
