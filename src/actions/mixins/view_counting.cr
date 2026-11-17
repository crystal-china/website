module ViewCounting
  # 记录文档或主题的一次浏览，返回显示用的计数；同一 IP 在 30 分钟内只计一次。
  private def record_view(record : Doc | Topic) : Int32
    table = record.class.table_name
    remote_ip = context.request.remote_ip
    view_count = record.view_count

    VIEW_COUNT_MUTEX.synchronize do
      VIEW_COUNT_CACHE.fetch("#{table}:#{record.id}:#{remote_ip}") do
        view_count = AppDatabase.query_one(
          "UPDATE #{table} SET view_count = view_count + 1 WHERE id = $1 RETURNING view_count",
          record.id,
          as: Int32
        )

        true
      end
    end

    view_count
  end
end
