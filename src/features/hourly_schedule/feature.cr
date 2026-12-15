require "./models/**"
require "./queries/**"
require "./operations/**"
require "./components/**"
require "./actions/**"
require "./tasks/**"
require "./markdown"

CronScheduler.define do
  at("0 0 1 * *") do
    now = Time.local
    Db::Seed::HourlyAvailabilityTask.run(now.year, now.month)
  end

  at("00 * * * * ") { MARKDOWN_CACHE.clear }
end
