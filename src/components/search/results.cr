class Search::Results < BaseComponent
  needs matches : Array(NamedTuple(title: String, url: String, snippet: String))
  needs comment_matches : Array(NamedTuple(title: String, url: String, snippet: String)) = [] of NamedTuple(title: String, url: String, snippet: String)
  needs query : String
  needs too_short : Bool = false

  def render : Nil
    if query.empty?
      para r("common.search_hint").t, class: "m-0 px-4 py-6 text-center text-sm text-gray-500"
    elsif too_short?
      para r(".too_short").t, class: "m-0 px-4 py-6 text-center text-sm text-gray-500"
    elsif matches.empty? && comment_matches.empty?
      para r(".no_matches").t, class: "m-0 px-4 py-6 text-center text-sm text-gray-500"
    else
      render_matches(entries: matches) unless matches.empty?

      unless comment_matches.empty?
        h3 r(".comments").t, class: "m-0 border-y border-gray-200 bg-gray-50 px-4 py-2 text-xs font-semibold text-gray-500"
        render_matches(entries: comment_matches)
      end
    end
  end

  private def render_matches(*, entries : Array(NamedTuple(title: String, url: String, snippet: String))) : Nil
    ul class: "m-0 list-none divide-y divide-gray-200 p-0" do
      entries.each do |match|
        mount(
          Search::Result,
          title: match[:title],
          url: match[:url],
          snippet: match[:snippet]
        )
      end
    end

    if entries.size == App::DEFAULT_PER_PAGE
      para r(".limit_hint").t(count: App::DEFAULT_PER_PAGE), class: "m-0 border-t border-gray-100 px-4 py-2 text-xs text-gray-500"
    end
  end
end
