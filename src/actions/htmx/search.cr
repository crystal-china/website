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

    query = q.to_s.strip

    if query.size < 2
      return component(
        ::Search::Results,
        matches: [] of NamedTuple(title: String, url: String, snippet: String),
        query: query,
        too_short: !query.empty?,
      )
    end

    matches = scope == "docs" ? search_docs(query) : search_topics(query)
    comment_matches = search_comments(query: query, scope: scope.not_nil!)

    # 传入两个 matches, 评论搜索结果和 （文档/主题）分开显示。
    component(
      ::Search::Results,
      matches: matches,
      comment_matches: comment_matches,
      query: query,
    )
  end

  private def search_docs(query : String) : Array(NamedTuple(title: String, url: String, snippet: String))
    DocNavigation.load
    pages_by_path = DocNavigation.pages_by_path

    sql = search_sql(
      table: "docs",
      columns: "path_index",
      content: "content",
      order_by: "pgroonga_score(tableoid, ctid) DESC, path_index"
    )

    AppDatabase.query_all(sql, query) do |rs|
      path, snippet = rs.read(String, String)

      {
        title:   pages_by_path[path]?.try(&.title) || path.split('/').last,
        url:     path,
        snippet: snippet,
      }
    end
  end

  private def search_topics(query : String) : Array(NamedTuple(title: String, url: String, snippet: String))
    # 与表达式索引一致，允许关键词分别出现在标题和正文中。
    sql = search_sql(
      table: "topics",
      columns: "id, title",
      content: "title || ' ' || content",
      order_by: "pgroonga_score(tableoid, ctid) DESC, id DESC",
      condition: "soft_deleted_at IS NULL"
    )

    AppDatabase.query_all(sql, query) do |rs|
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

  # 参数仅接受代码中固定的 SQL 片段；用户搜索词始终通过 $1 绑定。
  private def search_sql(
    *,
    table : String,
    columns : String,
    content : String,
    order_by : String,
    condition : String? = nil,
  ) : String
    filter = condition ? "#{condition} AND " : ""

    <<-SQL
    SELECT #{columns},
           COALESCE((pgroonga_snippet_html(#{content}, pgroonga_query_extract_keywords(pgroonga_query_escape($1::text)), 120))[1], '')
    FROM #{table}
    WHERE #{filter}(#{content}) &@~ pgroonga_query_escape($1::text)
    ORDER BY #{order_by}
    LIMIT #{App::DEFAULT_PER_PAGE}
    SQL
  end

  # 搜索当前范围内可见、未撤回的评论，结果链接定位到具体评论。
  private def search_comments(*, query : String, scope : String) : Array(NamedTuple(title: String, url: String, snippet: String))
    comments = CommentQuery.new.withdrawn(false)
    comments =
      if scope == "topics"
        comments.publicly_visible_topic_comments
      else
        comments.publicly_visible_comments.join_comment_section(CommentSectionQuery.new.doc_id.is_not_nil)
      end

    # 关键词是最后一个绑定参数；匹配和摘要复用它，不把用户输入拼入 SQL。
    search_parameter = "$#{comments.query.args.size + 1}"
    comments = comments.where("comments.content &@~ pgroonga_query_escape(#{search_parameter}::text)")
      .order_by("pgroonga_score(comments.tableoid, comments.ctid)", :desc)
      .id.desc_order
      .limit(App::DEFAULT_PER_PAGE)
    comments_sql = comments.query.select(
      "comments.id, comments.content, comment_sections.topic_id, comment_sections.doc_id, pgroonga_score(comments.tableoid, comments.ctid) AS score"
    )

    sql = <<-SQL
      WITH matches AS MATERIALIZED (
        #{comments_sql.statement}
      )
      SELECT matches.id, topics.title, docs.path_index,
             COALESCE((pgroonga_snippet_html(matches.content, pgroonga_query_extract_keywords(pgroonga_query_escape(#{search_parameter}::text)), 120))[1], '')
      FROM matches
      LEFT JOIN topics ON topics.id = matches.topic_id
      LEFT JOIN docs ON docs.id = matches.doc_id
      ORDER BY matches.score DESC, matches.id DESC
      SQL

    AppDatabase.query_all(sql, args: comments_sql.args + [query]) do |rs|
      id, topic_title, doc_path, snippet = rs.read(Int64, String?, String?, String)
      source_title = topic_title || DocNavigation.pages_by_path[doc_path.to_s]?.try(&.title) || doc_path.to_s

      {
        title:   r("search.results.comment_in").t(title: source_title),
        url:     ::Comments::Show.with(id: id).path,
        snippet: snippet,
      }
    end
  end
end
