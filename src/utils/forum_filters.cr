struct Forum::Filters
  getter node_slug : String?
  getter? following : Bool
  getter? only_show_unread : Bool
  getter? only_show_unanswered : Bool
  getter order_by : String

  def initialize(
    *,
    @node_slug : String? = nil,
    @following : Bool = false,
    @only_show_unread : Bool = false,
    @order_by : String = "desc",
    @only_show_unanswered : Bool = false,
  )
  end

  def index_path(*, node : String? = node_slug, order_by : String = self.order_by) : String
    Forum::Index.with(**query_params(node: node, order_by: order_by)).path
  end

  def query_params(*, node : String? = node_slug, order_by : String = self.order_by)
    {
      node:                 node == "" ? nil : node,
      following:            following? ? true : nil,
      only_show_unread:     only_show_unread? ? true : nil,
      order_by:             order_by.in?({"", "desc"}) ? nil : order_by,
      only_show_unanswered: only_show_unanswered? ? true : nil,
    }
  end

  def topic_path(*, id : Int64, node : String? = node_slug) : String
    Forum::Show.with(**query_params(node: node).merge(id: id)).path
  end

  def filtered? : Bool
    following? || only_show_unread? || only_show_unanswered?
  end
end
