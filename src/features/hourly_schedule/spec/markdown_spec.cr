require "../../../../spec/spec_helper"
require "../feature"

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
