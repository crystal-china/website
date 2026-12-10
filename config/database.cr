database_name = "crystal_china_#{LuckyEnv.environment}"

AppDatabase.configure do |settings|
  settings.credentials =
    Avram::Credentials.parse?(ENV["DATABASE_URL"]?) ||
      Avram::Credentials.new(
        database: ENV["POSTGRES_DB"]? || database_name,
        hostname: ENV["POSTGRES_HOST"]? || "127.0.0.1",
        port: ENV["POSTGRES_PORT"]?.try(&.to_i) || 5432,
        # Some common usernames are "postgres", "root", or your system username (run 'whoami')
        username: ENV["POSTGRES_USER"]? || "postgres",
        # Some Postgres installations require no password. Use "" if that is the case.
        password: ENV["POSTGRES_PASSWORD"]? || "postgres"
      )
  if (task = ARGV.first?) && task.in?({"db.migrate", "db.seed.required_data"})
    # 新增一个初始化标记，稍后会通过检测这个标记确定，是否存在正在执行初始化的数据库连接。
    connection_params = URI::Params.parse(settings.credentials.query.to_s)
    connection_params["application_name"] = "crystal_china:#{task}"
    settings.credentials.uri.query = connection_params.to_s
  end

  puts settings.credentials.url
end

Avram.configure do |settings|
  settings.database_to_migrate = AppDatabase

  # In production, allow lazy loading (N+1).
  # In development and test, raise an error if you forget to preload associations
  settings.lazy_load_enabled = LuckyEnv.production?

  # Always parse `Time` values with these specific formats.
  # Used for both database values, and datetime input fields.
  # settings.time_formats << "%F"
  settings.i18n_backend = Rosetta::AvramBackend.new
end
