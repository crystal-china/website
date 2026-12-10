module DatabaseInitializationServer
  include Rosetta::Translatable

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
      unless context.request.method == "HEAD"
        Rosetta.with_locale(Rosetta.default_locale) do
          message =
            if File.exists?("public/.initializing")
              r("errors.initialization_page.container_deployment").t
            else
              r("errors.initialization_page.manual_deployment").t
            end
          context.response << HTML
            .gsub("{{LOCALE}}", Rosetta.locale)
            .gsub("{{PAGE_TITLE}}", ::HTML.escape(r("errors.initialization_page.page_title").t))
            .sub("{{INITIALIZATION_MESSAGE}}", ::HTML.escape(message))
        end
      end
    end

    Process.on_terminate { setup_server.close }
    setup_server.listen(Lucky::Server.settings.host, Lucky::Server.settings.port)
    exit
  end
end
