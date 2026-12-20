# Load .env file before any other config or app code
require "lucky_env"
LuckyEnv.load?(".env")

# Require your shards here
require "lucky"
require "avram/lucky"
require "rosetta"
require "agate"
require "carbon"
require "authentic"
require "jwt"
require "crypto/subtle"
require "random/secure"
require "tartrazine" # optional dependency for markd to render markdown code block.
require "markd"
require "sanitize"
require "cron_scheduler"
require "time_in_words"
# require "lucky_cache"
require "cache"
require "captcha"
require "multi_auth"
# Providers are opt-in in multi_auth 1.2.
require "multi_auth/providers/github"
require "multi_auth/providers/google"
MultiAuth.config(
  "github",
  ENV["GITHUB_OAUTH_CLIENT_ID"]? || "",
  ENV["GITHUB_OAUTH_SECRET"]? || ""
)
MultiAuth.config(
  "google",
  ENV["GOOGLE_OAUTH_CLIENT_ID"]? || "",
  ENV["GOOGLE_OAUTH_SECRET"]? || ""
)
