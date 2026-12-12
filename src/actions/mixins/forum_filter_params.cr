module Forum::FilterParams
  macro included
    param node : String?
    param following : Bool = false
    param only_show_unread : Bool = false
    param order_by : String = "desc"
    param only_show_unanswered : Bool = false
  end

  private def forum_filters(*, node_slug : String? = node) : Forum::Filters
    Forum::Filters.new(
      node_slug: node_slug,
      following: following,
      only_show_unread: only_show_unread,
      order_by: order_by,
      only_show_unanswered: only_show_unanswered
    )
  end
end
