module UserMarkdown
  OPTIONS = Markd::Options.new(gfm: true, toc: false)

  def self.render(content : String, formatter : Tartrazine::Formatter = MarkdownFormatter.build) : NamedTuple(html: String, mentions: Array(String), referenced_topic_ids: Set(Int64))
    # UserMarkdownParser.parse 做的事情：
    # 1. 把合法的 @foo_bar 临时替换为占位符，避免用户名里的 _ 等字符被 Markdown 当作格式语法。
    # 2. Markd::Parser.parse
    # 3. 普通正文保留占位符；代码、已有链接、图片等位置恢复为普通 @zw963，以后不生成提及链接
    # 4. #主题ID 使用同样的占位符筛选流程，共用一次 Markdown 解析和节点遍历。
    # 5. ```info 代码块转换为提示框，其中的 @ 和 # 不生成链接或通知。
    document, mention_placeholder_regex, mention_name_map, topic_reference_placeholder_regex = UserMarkdownParser.parse(
      content,
      OPTIONS,
      formatter
    )

    html = Markd::HTMLRenderer.new(OPTIONS).render(document, formatter)
    # 先移除不可显示的内容，再生成提及链接和通知名单。
    html = UserHtmlSanitizer.new.process(html)
    html, mentions = add_mention_links(
      html,
      mention_placeholder_regex,
      mention_name_map
    )
    
    html, referenced_topic_ids = add_topic_reference_links(html, topic_reference_placeholder_regex)

    {html: html, mentions: mentions.to_a, referenced_topic_ids: referenced_topic_ids}
  end

  # 只为清理后仍然显示的 #主题ID 生成链接，并收集本次正文实际引用的主题。
  private def self.add_topic_reference_links(html : String, topic_reference_placeholder_regex : Regex?) : Tuple(String, Set(Int64))
    ids = Set(Int64).new

    return {html, ids} unless topic_reference_placeholder_regex

    html = html.gsub(topic_reference_placeholder_regex) do
      number = $1

      if (id = number.to_i64?)
        ids << id

        %(<a href="#{Forum::Show.with(id: id).path}" rel="nofollow">##{number}</a>)
      else
        "##{number}"
      end
    end

    {html, ids}
  end

  private def self.add_mention_links(html : String, mention_placeholder_regex : Regex?, mention_name_map : Hash(String, String)) : Tuple(String, Set(String))
    linked_names = Set(String).new

    return {html, linked_names} if mention_name_map.empty?

    html = html.gsub(mention_placeholder_regex.not_nil!) do
      login_name = mention_name_map[$1]
      login_name_lower = login_name.downcase

      # 页面也只链接前五个不同用户名
      if linked_names.size >= UserMarkdownParser::MAX_MENTIONS && !login_name_lower.in?(linked_names)
        "@#{login_name}"
      else
        linked_names << login_name_lower

        %(<a href="#{HTML.escape(Users::Show.with(login_name: login_name).path)}" rel="nofollow">@#{HTML.escape(login_name)}</a>)
      end
    end

    {html, linked_names}
  end
end
