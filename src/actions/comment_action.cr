abstract class CommentAction < BrowserAction
  include Lucky::Paginator::BackendHelpers
  include Auth::AllowGuests
  include MarkdownFormatter
  include CommentVisibility

  private def topic_closed_response : Lucky::Response
    context.response.headers["X-Error-Code"] = "topic_closed"

    head 409
  end

  def comments_pagination(
    comment_section_id : Int64? = nil,
    root_id : Int64? = nil,
    order_by : String = "desc",
  ) : NamedTuple(
    count: Int32 | Int64,
    comments: Array(Comment),
    page: Lucky::Paginator?,
    url: String,
    order_by: String,
  )
    return {count: 0, comments: [] of Comment, page: nil, url: "", order_by: "desc"} unless order_by.in?("desc", "asc", "score")

    raise ArgumentError.new("comment_section_id 和 root_id 必须且只能提供一个") if comment_section_id.nil? == root_id.nil?

    if comment_section_id
      q = CommentQuery.new.comment_section_id(comment_section_id).parent_id.is_nil
      url = "/htmx/comments?comment_section_id=#{comment_section_id}"
      item_count = CommentSectionQuery.find(comment_section_id).root_comments_count
    else
      root_id = root_id.not_nil!
      q = CommentQuery.new.root_id(root_id)
      url = "/htmx/comments?root_id=#{root_id}"
      item_count = CommentQuery.find(root_id).descendants_count
    end

    q = case order_by
        when "score"
          q.score.desc_order.id.desc_order
        when "asc"
          q.floor.asc_order
        else
          q.floor.desc_order
        end
    q = q.preload_user
    q = q.preload_parent &.preload_user

    if (me = current_user)
      q = q.preload_reactions &.user_id(me.id)
    end

    # Avram 的 paginate 总会执行 COUNT；这里复用数据库 trigger 维护的计数。
    page = Lucky::Paginator.new(
      page: paginator_page,
      per_page: App::SMALL_PER_PAGE,
      item_count: item_count,
      full_path: context.request.resource
    )
    comments = if page.item_count.zero?
                 [] of Comment
               else
                 q.limit(page.per_page).offset(page.offset).results
               end

    {
      count:    page.item_count,
      comments: comments,
      page:     page,
      url:      url,
      order_by: order_by,
    }
  end
end
