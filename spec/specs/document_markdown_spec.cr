require "../spec_helper"

describe MarkdownHelpers do
  it "keeps documents without front matter intact" do
    source = "正文\n\n---\n\n更多正文"
    header, body = MarkdownHelpers.split_yml_header(source: source)
    parsed = MarkdownHelpers.parse_yml_header(header: header)

    header.should be_nil
    body.should eq(source)
    parsed[:title].should be_nil
    parsed[:sub_title].should be_nil
  end

  it "accepts empty YAML headers and preserves the body" do
    ["", "  ", "# No metadata", "null"].each do |header_text|
      source = "---\n#{header_text}\n---\n\n正文\n"
      header, body = MarkdownHelpers.split_yml_header(source: source)
      parsed = MarkdownHelpers.parse_yml_header(header: header)

      parsed[:title].should be_nil
      parsed[:sub_title].should be_nil
      body.should eq("\n正文\n")
    end
  end

  it "still rejects malformed YAML headers" do
    expect_raises(YAML::ParseException) do
      MarkdownHelpers.parse_yml_header(header: "title: [")
    end
  end

  it "extracts metadata and the body without changing the original source" do
    source = "---\ntitle: 中文标题\nsub_title: 中文说明\n---\n\n**正文**\n"
    header, body = MarkdownHelpers.split_yml_header(source: source)
    parsed = MarkdownHelpers.parse_yml_header(header: header)

    header.should eq("title: 中文标题\nsub_title: 中文说明")
    body.should eq("\n**正文**\n")
    parsed[:title].should eq("中文标题")
    parsed[:sub_title].should eq("中文说明")
    source.should eq("---\ntitle: 中文标题\nsub_title: 中文说明\n---\n\n**正文**\n")
  end

  it "supports both subtitle spellings and prefers sub_title" do
    parsed = MarkdownHelpers.parse_yml_header(header: "subtitle: Alias")
    parsed[:sub_title].should eq("Alias")

    parsed = MarkdownHelpers.parse_yml_header(header: "sub_title: Preferred\nsubtitle: Alias")
    parsed[:sub_title].should eq("Preferred")
  end

  it "splits the YAML header and body without parsing or validating the header" do
    source = "---\ntitle: [\n---\n\n**正文**\n"
    header, body = MarkdownHelpers.split_yml_header(source: source)

    header.should eq("title: [")
    body.should eq("\n**正文**\n")
  end
end

describe Docs::Markdown do
  it "renders ordinary document Markdown without requiring an optional feature" do
    html = Docs::Markdown.new(
      source: "# Document\n\n**Body**",
      cache_key: "document-markdown-without-features",
      formatter: MarkdownFormatter.build,
      current_user: nil
    ).render_to_string

    html.should contain("<strong>Body</strong>")
    XML.parse_html(html).xpath_node("//div[@class='prose']/h1").not_nil!.content.should contain("Document")
  ensure
    MARKDOWN_CACHE.clear
  end
end
