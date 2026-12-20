# Add seeds here that are *required* for your app to work.
# For example, you might need at least one admin user or you might need at least
# one category for your blog posts for the app to work.
#
# Use `Db::Seed::SampleData` if your only want to add sample data helpful for
# development.
class Db::Seed::RequiredData < LuckyTask::Task
  summary "Add database records required for the app to work"

  def call : Nil
    # Using a Avram::Factory:
    #
    # Use the defaults, but override just the email
    # UserFactory.create &.email("me@example.com")

    # Using a SaveOperation:
    #
    # SaveUser.create!(email: "me@example.com", nickname: "Jane")
    #
    # You likely want to be able to run this file more than once. To do that,
    # only create the record if it doesn't exist yet:
    #
    # unless UserQuery.new.email("me@example.com").first?
    #  SaveUser.create!(email: "me@example.com", nickname: "Jane")
    # end

    # 先创建默认 Space；空库中第一条记录的 ID 与 Space::DEFAULT_ID 一致。
    unless Space::BaseQuery.new.any?
      Space::SaveOperation.create!(
        name: "Crystal 中文社区",
        slug: "default"
      )
    end

    # 只初始化空表；改名或删除默认节点后，重复运行不能再补回旧配置。
    unless NodeQuery.new.any?
      [
        {"综合讨论", "general", "Crystal 语言及其生态相关的综合讨论。", "#16a34a", 100},
        {"求助", "help", "使用 Crystal 时遇到的问题与解决方案。", "#db2777", 90},
        {"新闻", "news", "Crystal 语言、社区及生态的最新动态。", "#f59e0b", 80},
        {"项目与工具", "projects", "分享使用 Crystal 构建的项目、库与开发工具。", "#64748b", 70},
        {"学习资源", "learning", "教程、书籍及其他 Crystal 学习资料。", "#9333ea", 60},
        {"招聘", "jobs", "与 Crystal 相关的工作和合作机会。", "#0284c7", 50},
      ].each do |name, slug, summary, color, position|
        SaveNode.create!(
          name: name,
          slug: slug,
          summary: summary,
          color: color,
          position: position
        )
      end
    end

    create_super_admin

    puts "Done adding required data"
  end

  # 已有账号保持不变；缺失时优先使用环境变量，否则交互式询问初始密码。
  private def create_super_admin : Nil
    email = User.super_admin_email
    return if email.blank?
    return if UserQuery.new.email(email).any?

    password = ENV.fetch("SUPER_ADMIN_PASSWORD", "")
    if !LuckyEnv.test? && STDIN.tty? && password.blank?
      output.print "Super admin password: "
      output.flush
      password = STDIN.noecho(&.gets).to_s
      output.puts
      abort "Super admin password must not be blank." unless password.present?
    end

    return unless password.present?

    unless password.size >= PasswordValidations::MIN_PASSWORD_LENGTH && password.bytesize <= PasswordValidations::MAX_PASSWORD_LENGTH
      abort "SUPER_ADMIN_PASSWORD must be at least 6 characters and at most 72 bytes."
    end

    User::SaveOperation.create!(
      email: email,
      nickname: "社区管理员",
      login_name: "admin",
      encrypted_password: Authentic.generate_encrypted_password(password)
    )

    puts "Created super admin #{email}"
  end
end
