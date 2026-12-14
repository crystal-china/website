require "../spec_helper"

private class UserMarkdownHarness
  include PageHelpers
end

describe UserHtmlSanitizer do
  renderer = UserMarkdownHarness.new
  formatter = MarkdownFormatter.build

  it "removes scripts, event handlers, unsafe URLs, styles, and unknown classes" do
    html = renderer.user_markdown(<<-MARKDOWN, formatter: formatter)
    <script>alert("script")</script>
    <img src="avatar.png" onerror="alert('image')">
    <a href="javascript:alert('link')">unsafe link</a>
    <span class="hidden" style="position: fixed">styled text</span>
    MARKDOWN

    html.should_not contain("<script")
    html.should_not contain("onerror")
    html.should_not contain("javascript:")
    html.should_not contain("position: fixed")
    html.should_not contain("class=\"hidden\"")
    html.should contain("unsafe link")
    html.should contain("styled text")
  end

  it "preserves safe Markdown and safe links" do
    html = renderer.user_markdown("**strong** [Crystal](https://crystal-lang.org)", formatter: formatter)

    html.should contain("<strong>strong</strong>")
    html.should contain(%(href="https://crystal-lang.org"))
    html.should contain(%(rel="nofollow"))
  end

  it "preserves info callouts and syntax highlighting" do
    html = renderer.user_markdown(<<-MARKDOWN, formatter: formatter)
    ```info
    callout body

    # callout heading
    ```

    ```crystal
    puts "hello"
    ```
    MARKDOWN

    html.should contain(%(class="box info"))
    html.should contain(%(class="titlebar block"))
    html.should contain("<h1>callout heading</h1>")
    html.should_not contain("#anchor-")
    html.should contain(%(<pre class="b">))
    html.should contain(%(style="user-select: none;"))
  end

  it "preserves diff code blocks and highlighting after sanitizing" do
    rendered = UserMarkdown.render(<<-MARKDOWN)
    测试一下 diff

    ```diff
    diff --git a/app.yml b/app.yml
    --- a/app.yml
    +++ b/app.yml
    @@ -1,2 +1,3 @@
    -  newest: Newest
    +  sort_selector:
    +    newest: Newest
    +#1234 @example
    ```
    MARKDOWN
    document = XML.parse_html(rendered[:html])
    code = document.xpath_node("//pre/code").not_nil!

    code.xpath_nodes(".//span[@class='gd']").map(&.content).join.should contain("-  newest: Newest")
    code.xpath_nodes(".//span[@class='gi']").map(&.content).join.should contain("+  sort_selector:")
    code.xpath_nodes(".//span[@class='gh']").map(&.content).join.should contain("diff --git")
    code.xpath_nodes(".//span[@class='gu']").map(&.content).join.should contain("@@ -1,2 +1,3 @@")
    code.content.should contain("+#1234 @example")
    code.content.should_not contain("```")
    code.xpath_nodes(".//a").should be_empty
    rendered[:mentions].should be_empty
    rendered[:referenced_topic_ids].should be_empty
  end

  it "links valid mentions without requiring an existing user or changing the source" do
    content = "谢谢 @_zw_963，感谢你_。还有 @a_b_c、@Some.User-23 和 @Crystalist_123456。"
    original = content.dup
    html = renderer.user_markdown(content, formatter: formatter)

    ["_zw_963", "a_b_c", "Some.User-23", "Crystalist_123456"].each do |login_name|
      html.should contain(%(href="/users/#{login_name}/profile"))
      html.should contain(">@#{login_name}</a>")
    end
    content.should eq(original)
  end

  it "does not collect mentions removed by sanitization" do
    rendered = UserMarkdown.render("text <iframe>@zw963</iframe>")

    rendered[:html].should_not contain("/users/zw963/profile")
    rendered[:mentions].should be_empty
  end

  it "does not count removed mentions toward the five-person limit" do
    hidden = (1..5).map { |index| "@hidden#{index}" }.join(" ")
    visible = (1..5).map { |index| "visible#{index}" }
    source = "text <iframe>#{hidden}</iframe> #{visible.map { |name| "@#{name}" }.join(" ")} @overflow"
    rendered = UserMarkdown.render(source)
    links = XML.parse_html(rendered[:html]).xpath_nodes("//a")

    rendered[:mentions].should eq(visible)
    links.map(&.["href"]).should eq(visible.map { |name| "/users/#{name}/profile" })
    links.each(&.["rel"].should(eq("nofollow")))
    rendered[:html].should contain("@overflow")
    rendered[:html].should_not contain("USERMENTION")
  end

  it "preserves formatting and punctuation around mentions" do
    html = renderer.user_markdown("**@zw963** _@a_b_c_ @some.user. @zw963 @zw963", formatter: formatter)

    html.should contain(%(<strong><a href="/users/zw963/profile"))
    html.should contain(%(<em><a href="/users/a_b_c/profile"))
    html.should contain(">@some.user</a>.")
    html.scan(%(href="/users/zw963/profile")).size.should eq(3)
  end

  it "links mentions next to Chinese text or after an underscore" do
    ["@zw963中文", "hello_@zw963", "_@zw963_"].each do |content|
      html = renderer.user_markdown(content, formatter: formatter)

      html.should contain(%(href="/users/zw963/profile"))
      html.should contain(">@zw963</a>")
    end
  end

  it "does not link mentions in code, existing links, images, or raw HTML links" do
    html = renderer.user_markdown(<<-MARKDOWN, formatter: formatter)
    `@_zw_963`

    ```crystal
    puts "@_zw_963"
    ```

    [@_zw_963](https://example.com/@_zw_963)
    ![@_zw_963](https://example.com/@_zw_963.png)
    <a href="https://example.com">@_zw_963</a>
    <code>@_zw_963</code>
    MARKDOWN

    html.should_not contain("/users/")
    html.should_not contain("USERMENTIONTOKEN")
    html.should contain("<code>@_zw_963</code>")
    html.should contain(%(href="https://example.com/@_zw_963"))
    html.should contain(%(alt="@_zw_963"))
    html.should contain(%(src="https://example.com/@_zw_963.png"))
  end

  it "respects odd and even backslashes before mentions without changing the source" do
    ["zw963", "_zw_963", "a_b_c", "some.user"].each do |login_name|
      (0..5).each do |count|
        source = "谢谢 #{"\\" * count}@#{login_name}。"
        original = source.dup
        rendered = UserMarkdown.render(source)
        document = XML.parse_html(rendered[:html])

        if count.odd?
          rendered[:html].should_not contain("/users/")
          rendered[:mentions].should be_empty
        else
          rendered[:html].should contain(%(href="/users/#{login_name}/profile"))
          rendered[:mentions].should eq([login_name])
        end

        document.xpath_node("//p").not_nil!.content.should eq("谢谢 #{"\\" * (count // 2)}@#{login_name}。")
        source.should eq(original)
      end
    end
  end

  it "preserves reference links and images without collecting mention recipients" do
    [
      {"[@zw963]", "[@zw963]"},
      {"[@Zw963]", "[@ZW963]"},
      {"[@a_b_c][]", "[@A_B_C]"},
      {"[@some.user][@some.user]", "[@SOME.USER]"},
      {"[manual link][@Name-23]", "[@name-23]"},
      {"[@aW]", "[@aw]"},
      {"[@a0E]", "[@A0e]"},
      {"![@a_b_c][]", "[@A_B_C]"},
    ].each do |label, definition|
      source = "#{label}\n\n#{definition}: https://example.com/reference"
      rendered = UserMarkdown.render(source)

      rendered[:html].should contain("https://example.com/reference")
      rendered[:html].should_not contain("/users/")
      rendered[:mentions].should be_empty
    end
  end

  it "keeps encoded usernames distinct and preserves their displayed spelling" do
    [
      ["a_b", "a01b", "a00b", "foo.END", "abc00"],
      ["aw", "aW", "a0v", "a0V", "a0E"],
    ].each do |login_names|
      rendered = UserMarkdown.render(login_names.map { |name| "@#{name}" }.join(" "))

      login_names.each do |login_name|
        rendered[:html].should contain(%(href="/users/#{login_name}/profile"))
        rendered[:html].should contain(">@#{login_name}</a>")
      end
      rendered[:mentions].should eq(login_names.map(&.downcase).uniq!)
    end
  end

  it "does not include following decoded entities in a placeholder" do
    rendered = UserMarkdown.render("@foo&#69;ND")

    rendered[:html].should contain(">@foo</a>END")
    rendered[:mentions].should eq(["foo"])

    rendered = UserMarkdown.render("@foo&#48;E")

    rendered[:html].should contain(">@foo</a>0E")
    rendered[:mentions].should eq(["foo"])
  end

  it "does not link invalid handles, emails, or partial usernames" do
    html = renderer.user_markdown("@a__b @a._b @abcdefghijklmnopqrstu test@some.user @zw963@example.com @x", formatter: formatter)

    html.should_not contain("/users/")
  end

  it "keeps literal placeholder-like text and displays callout mentions without links" do
    html = renderer.user_markdown("USERMENTIONTOKEN0END\n\n```info\n谢谢 @zw963\n```", formatter: formatter)

    html.should contain("USERMENTIONTOKEN0END")
    html.should contain(%(class="box info"))
    html.should contain("@zw963")
    html.should_not contain(%(href="/users/zw963/profile"))
  end

  it "links only the first five distinct handles and permits repeated mentions" do
    content = "@Person5 @PERSON5 @Person4 @Person3 @Person2 @Person1 @Person0 @Person5"
    html = renderer.user_markdown(content, formatter: formatter)
    ["Person5", "PERSON5", "Person4", "Person3", "Person2", "Person1"].each do |login_name|
      html.should contain(%(href="/users/#{login_name}/profile"))
    end
    html.should_not contain(%(href="/users/Person0/profile"))
    html.should contain("@Person0")
    html.scan(%(href="/users/Person5/profile")).size.should eq(2)
  end
end

describe "Documentation Markdown" do
  formatter = MarkdownFormatter.build

  it "converts every info fence without converting ordinary code blocks" do
    html = MarkdownHelpers.render(source: <<-MARKDOWN, formatter: formatter)
    ```info
    **First callout**
    ```

    > ~~~info
    > Second callout
    > ~~~

    ```text
    Ordinary code
    ```
    MARKDOWN
    document = XML.parse_html(html)

    document.xpath_nodes("//div[@class='box info']").size.should eq(2)
    document.xpath_node("//div[@class='box info']//strong[text()='First callout']").should_not be_nil
    document.xpath_node("//blockquote/div[@class='box info']").not_nil!.content.should contain("Second callout")
    document.xpath_node("//pre/code").not_nil!.content.should contain("Ordinary code")
  end

  it "renders info callouts inside blockquotes" do
    html = MarkdownHelpers.render(source: <<-MARKDOWN, formatter: formatter)
    > ```info
    > **callout body** @zw963
    > ```
    MARKDOWN

    html.should contain("<blockquote>")
    html.should contain(%(class="box info"))
    html.should contain("<strong>callout body</strong>")
    html.should contain("@zw963")
    html.should_not contain("/users/")
  end

  it "leaves info examples inside longer code fences unchanged" do
    html = MarkdownHelpers.render(source: <<-MARKDOWN, formatter: formatter)
    ````
    ```info
    example body
    ```
    ````
    MARKDOWN

    html.should contain("<pre><code>")
    html.should contain("```info\nexample body\n```")
    html.should_not contain(%(class="box info"))
  end

  it "preserves documentation heading anchors and trusted HTML" do
    html = MarkdownHelpers.render(source: "# Heading\n\n<div data-table-scheduler></div>", formatter: formatter)

    html.should contain("#anchor-Heading")
    html.should contain(%(<div data-table-scheduler></div>))
  end
end
