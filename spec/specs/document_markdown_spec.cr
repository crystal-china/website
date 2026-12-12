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
  around_each do |example|
    MARKDOWN_CACHE.clear
    example.run
  ensure
    MARKDOWN_CACHE.clear
  end

  it "refreshes schedule data and viewer-specific controls for every rendering" do
    source = "# Schedule\n\nTableScheduler20250703 year: 2099, month: 7"
    cache_key = "document-markdown-schedule"
    formatter = MarkdownFormatter.build
    admin = UserFactory.create &.role(User::Role::Admin)
    record = SaveHourlyAvailability.create!(date: "2099-07-02", hour: "10:00", available: true)

    guest_html = Docs::Markdown.new(
      source: source,
      cache_key: cache_key,
      formatter: formatter,
      current_user: nil
    ).render_to_string
    guest_document = XML.parse_html(guest_html)
    guest_document.xpath_nodes("//td").map(&.content).should contain("🟢")
    guest_document.xpath_node("//button").should be_nil
    guest_document.xpath_node("//table").should_not be_nil
    guest_html.should_not contain("TableScheduler20250703")

    SaveHourlyAvailability.update!(record, available: false, comment: "Reserved")
    admin_html = Docs::Markdown.new(
      source: source,
      cache_key: cache_key,
      formatter: formatter,
      current_user: admin
    ).render_to_string
    admin_document = XML.parse_html(admin_html)

    admin_document.xpath_node("//td/button").not_nil!.content.should eq("🔴")
    admin_document.xpath_node("//td[@data-tooltip='Reserved']").should_not be_nil

    guest_html = Docs::Markdown.new(
      source: source,
      cache_key: cache_key,
      formatter: formatter,
      current_user: nil
    ).render_to_string
    guest_document = XML.parse_html(guest_html)

    guest_document.xpath_nodes("//td").map(&.content).should contain("🔴")
    guest_document.xpath_node("//button | //td[@data-tooltip]").should be_nil
  end
end
