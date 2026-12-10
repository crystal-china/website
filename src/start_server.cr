require "./app"
require "./server/baked_file_system_mounter"
require "./server/database_initialization_server"
require "option_parser"
require "lucky_task"
require "../tasks/**"
require "avram/lucky/tasks"

remaining_args = [] of String

if (arg = ARGV.first?) && !arg.starts_with?("-")
  ENV["LUCKY_TASK"] = "true"
  LuckyTask::Runner.run
  exit 0
end

OptionParser.parse do |opt|
  opt.banner = "Usage: crystal_china [options] [task] [task options]"

  opt.on("-h", "--help", "Show this help message and exit") do
    puts opt
    puts
    puts "Available tasks:"
    puts LuckyTask::Runner.tasks_list
    exit
  end

  opt.on("-v", "--version", "Show version") do
    puts App::VERSION
    exit
  end

  opt.invalid_option do |flag|
    abort "Invalid option: #{flag}\n\n#{opt}"
  end

  opt.missing_option do |flag|
    abort "Missing option for #{flag}\n\n#{opt}"
  end

  opt.unknown_args do |args|
    remaining_args = args
  end
end

DocNavigation.load

Habitat.raise_if_missing_settings!

if LuckyEnv.development?
  Avram::Migrator::Runner.new.ensure_migrated!
  Avram::SchemaEnforcer.ensure_correct_column_mappings!
  # elsif LuckyEnv.production?
  # Avram::Migrator::Runner.new.run_pending_migrations
end

DatabaseInitializationServer.load

super_admin_email = User.super_admin_email

if super_admin_email.empty?
  STDOUT.puts "No super admin configured. Administration is unavailable."
elsif !UserQuery.new.email(super_admin_email).any?
  STDOUT.puts "Super admin #{super_admin_email} has no account. Remove it from the SUPER_ADMIN_EMAIL environment variable, register the account, then add it back."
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
