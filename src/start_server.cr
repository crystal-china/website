require "./app"
require "./server/baked_file_system_mounter"

DocNavigation.load

Habitat.raise_if_missing_settings!

if LuckyEnv.development?
  Avram::Migrator::Runner.new.ensure_migrated!
  Avram::SchemaEnforcer.ensure_correct_column_mappings!
  # elsif LuckyEnv.production?
  # Avram::Migrator::Runner.new.run_pending_migrations
end

if User::SUPER_ADMIN_EMAILS.empty?
  STDOUT.puts "No super admin configured. Administration is unavailable."
else
  User::SUPER_ADMIN_EMAILS.each do |email|
    unless UserQuery.new.email(email).any?
      STDOUT.puts "Super admin #{email} has no account. Remove it from the SUPER_ADMIN_EMAILS environment variable, register the account, then add it back."
    end
  end
end

if LuckyEnv.production?
  BaseEmail.configure_smtp(Space::BaseQuery.new.id(Space::DEFAULT_ID).first?)
end

app_server = AppServer.new

Process.on_terminate do
  app_server.close
end

private def running_at_background : Colorize::Object(String)
  extra_space_for_emoji = 1
  (" " * (running_at_message.size + extra_space_for_emoji)).colorize.on_cyan
end

private def running_at_message : String
  "   🎉 App running at http://#{Lucky::ServerSettings.host}:#{Lucky::ServerSettings.port}   "
end

private def print_running_at : Nil
  STDOUT.puts ""
  STDOUT.puts running_at_background
  STDOUT.puts running_at_message.colorize.on_cyan.black
  STDOUT.puts running_at_background
  STDOUT.puts ""
end

print_running_at if LuckyEnv.development?

app_server.listen
