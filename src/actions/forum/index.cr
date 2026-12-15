class Forum::Index < ForumAction
  include Auth::AllowGuests
  include Forum::FilterParams

  before require_sign_in_for_filters

  get "/forum" do
    query = TopicQuery.new
    query = case order_by
            when "asc"
              query.id.asc_order
            when "score"
              query.score.desc_order.id.desc_order
            when "desc"
              query.last_active_at.desc_order.id.desc_order
            else
              return error_response(status: 400)
            end

    me = current_user

    if following && me
      query = query.join_topic_follows(followed_topic_query(me.id))
    end

    if only_show_unread && me
      query = query.recently_unread_by(me.id)
    end

    query = query.replies_count(0) if only_show_unanswered

    if (node_slug = node)
      current_node = NodeQuery.new.slug(node_slug).first?
      query = query.node_id(current_node.id) if current_node
    end

    filters = forum_filters(node_slug: current_node.try(&.slug))

    # 置顶区独立于普通列表，仅跟随节点选择，不受关注、未读和分页限制。
    pinned_topics_query = TopicQuery.new
      .pinned_at.is_not_nil
      .pinned_at.desc_order
      .id.desc_order
    pinned_topics_query = pinned_topics_query.node_id(current_node.id) if current_node
    pinned_topic_links = TopicLink.from_query(source: pinned_topics_query).results

    if filters.filtered?
      # 关注可以按照节点过滤，未读会受七天窗口影响，所以，不使用 counter
      pages, topics = paginate(query, per_page: App::DEFAULT_PER_PAGE)
    else
      item_count = current_node ? current_node.topics_count : context.site_space.not_nil!.topics_count
      pages = Lucky::Paginator.new(
        page: paginator_page,
        per_page: App::DEFAULT_PER_PAGE,
        item_count: item_count,
        full_path: context.request.resource
      )
      topics = query.limit(pages.per_page).offset(pages.offset)
    end

    topic_summaries = TopicSummary.from_query(source: topics)
      .preload_user
      .preload_node
      .preload_last_reply_user
      .results

    topic_ids = topic_summaries.map(&.id)
    pinned_topic_ids = pinned_topic_links.map(&.id)
    unread_topic_ids = Set(Int64).new

    if me
      # 批量取得普通列表和置顶区的未读标记；置顶主题不一定符合未读筛选。
      unread_topic_ids = if only_show_unread
                           # 这里直接查 (topic_ids + pinned_topic_ids) 也能得到正确的结果。
                           # 但是在置顶为空时，下面只查询 pinned topic ids 提前返回不执行数据库查询
                           # 如果合并，总是会执行查询，因此不合并。
                           unread_pinned_topic_ids = TopicReading.unread_ids(
                             user_id: me.id,
                             topic_ids: pinned_topic_ids
                           )

                           topic_ids.to_set | unread_pinned_topic_ids
                         else
                           TopicReading.unread_ids(
                             user_id: me.id,
                             topic_ids: (topic_ids + pinned_topic_ids).uniq
                           )
                         end
    end

    html(
      Forum::IndexPage,
      topic_summaries: topic_summaries,
      pinned_topic_links: pinned_topic_links,
      latest_topic_links: latest_topic_links,
      pages: pages,
      node: current_node,
      filters: filters,
      unread_node_ids: unread_node_ids(filters: filters),
      unread_topic_ids: unread_topic_ids
    )
  end

  private def require_sign_in_for_filters : Lucky::Response | Lucky::ActionPipes::Continue
    return continue unless following || only_show_unread

    require_sign_in
  end
end
