require "../src/app"
require "../tasks/generate_sitemap"

CronScheduler.define do
  at("17 2 * * *") { GenerateSitemapTask.run } if LuckyEnv.production?
  # MemoryStore 读取 keys 时会顺便删除已经过期的浏览记录。
  at("23 3 * * *") { VIEW_COUNT_CACHE.keys }
  at("*/5 * * * *") { ONLINE_PRESENCE.flush }
end
