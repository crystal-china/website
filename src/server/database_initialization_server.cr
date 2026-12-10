module DatabaseInitializationServer
  HTML = {{ read_file("#{__DIR__}/database_initialization.html") }}

  def self.load : Nil
    return unless LuckyEnv.production?

    tables_exist = AppDatabase.query_one(<<-SQL, as: Bool)
      SELECT to_regclass('users') IS NOT NULL
         AND to_regclass('spaces') IS NOT NULL
      SQL

    return if tables_exist && Space::BaseQuery.new.id(Space::DEFAULT_ID).any?

    STDOUT.puts "Database initialization is incomplete. Serving setup instructions until Web is restarted."

    setup_server = HTTP::Server.new do |context|
      context.response.status_code = 503
      context.response.content_type = "text/html; charset=utf-8"
      context.response.headers["Cache-Control"] = "no-store"
      context.response << HTML unless context.request.method == "HEAD"
    end

    Process.on_terminate { setup_server.close }
    setup_server.listen(Lucky::Server.settings.host, Lucky::Server.settings.port)
    exit
  end
end
