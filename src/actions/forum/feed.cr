require "xml"

class Forum::Feed < BrowserAction
  include Auth::AllowGuests
  include MarkdownFormatter
  include PageHelpers

  accepted_formats [:xml, :rss], default: :rss

  # Lucky strips the format suffix before matching: /forum/feed.xml matches this route.
  get "/forum/feed" do
    topics = TopicQuery.new.created_at.desc_order.limit(20).preload_node.results

    body = XML.build(encoding: "UTF-8") do |xml|
      xml.element(
        "rss",
        "xmlns:atom": "http://www.w3.org/2005/Atom",
        version: "2.0"
      ) do
        xml.element("channel") do
          xml.element("title") { xml.text context.site_space.try(&.name) || r("common.site_name").t }
          xml.element("description") { xml.text r(".description").t }
          xml.element("link") { xml.text Forum::Index.url }
          xml.element(
            "atom",
            "link",
            nil,
            rel: "self",
            href: Forum::Feed.url
          )

          if (latest_topic = topics.first?)
            xml.element("lastBuildDate") { xml.text latest_topic.created_at.to_rfc2822 }
          end

          topics.each do |topic|
            url = Forum::Show.with(id: topic.id).url

            xml.element("item") do
              xml.element("guid", "isPermaLink": true) { xml.text url }
              xml.element("pubDate") { xml.text topic.created_at.to_rfc2822 }
              xml.element("title") { xml.text topic.title }
              xml.element("category") { xml.text topic.node.name }
              xml.element("link") { xml.text url }
              xml.element("description") { xml.cdata(topic.content_html || user_markdown(topic.content, formatter: formatter)) }
            end
          end
        end
      end
    end

    xml body, content_type: "application/rss+xml"
  end
end
