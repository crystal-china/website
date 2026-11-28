require "../spec_helper"

private def account_client(response : HTTP::Client::Response) : ApiClient
  headers = HTTP::Headers.new
  HTTP::Cookies.from_server_headers(response.headers).add_request_headers(headers)

  ApiClient.new.headers(Cookie: headers["Cookie"])
end

private def account_sign_in(user : User) : ApiClient
  response = ApiClient.new.post("/sign_in", user: {login: user.login_name, password: "password"})
  response.status_code.should eq(303)

  account_client(response)
end

describe "Account management" do
  around_each do |example|
    admin_emails = User::SUPER_ADMIN_EMAILS.dup
    User::SUPER_ADMIN_EMAILS.replace(["account-admin@example.com"])

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      example.run
    end
  ensure
    if admin_emails
      User::SUPER_ADMIN_EMAILS.replace(admin_emails)
    end
  end

  it "retains events and actor IDs when actors are deleted" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA account_management_migration_spec"
      AppDatabase.exec "SET LOCAL search_path TO account_management_migration_spec"
      AppDatabase.exec "CREATE TABLE users (id bigint PRIMARY KEY)"
      AppDatabase.exec "INSERT INTO users VALUES (1)"

      migration = CreateUserAudit::V20250315162146.new
      migration.migrate
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.exec "INSERT INTO user_audits (user_id, actor_id, kind) VALUES (1, 1, 5), (1, 1, 4)"
      AppDatabase.query_all("SELECT actor_id FROM user_audits ORDER BY id", as: Int64?).should eq([1_i64, 1_i64])
      AppDatabase.exec "DELETE FROM users WHERE id = 1"
      AppDatabase.query_one("SELECT actor_id FROM user_audits WHERE id = 1", as: Int64?).should eq(1_i64)
      AppDatabase.query_one("SELECT count(*) FROM user_audits", as: Int64).should eq(2)

      migration.reset_prepared_statements
      migration.rollback
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.query_one("SELECT count(*) FROM information_schema.tables WHERE table_schema = 'account_management_migration_spec' AND table_name = 'user_audits'", as: Int64).should eq(0)

      AppDatabase.rollback
    end
  end

  it "lets admins open the shared editor for another user and bypass the rename deadline" do
    admin = UserFactory.create &.email("account-admin@example.com")
    user = UserFactory.create &.created_at(Time.utc - 30.days)
    client = account_sign_in(admin)
    profile = client.get(Users::Show.with(login_name: user.login_name).path)
    response = client.get("/users/#{user.id}/edit")
    document = XML.parse_html(response.body)

    profile.body.should contain("/users/#{user.id}/edit")
    response.status_code.should eq(200)
    document.xpath_node("//input[@name='user:login_name']").not_nil!["readonly"]?.should be_nil
    document.xpath_node("//main//section/header/a").not_nil!.content.should eq("回到个人主页")
    document.xpath_node("//form[@action='/users/#{user.id}']").should_not be_nil
    button = document.xpath_node("//button[@hx-delete='/admin/users/#{user.id}/remove_password']").not_nil!

    button["type"].should eq("button")
    button["hx-target"].should eq("#user-password-status")
    button["hx-swap"].should eq("outerHTML")
    flash_container = document.xpath_node("//div[@id='page-flash']").not_nil!

    flash_container["role"].should eq("status")
    flash_container["class"].split.should contain("fixed")
    document.xpath_node("//p/button[@hx-delete='/admin/users/#{user.id}/remove_password']").should_not be_nil
    document.xpath_nodes("//main//form").size.should eq(1)
    document.xpath_nodes("//form//form").should be_empty

    response = client.put("/users/#{user.id}", user: {login_name: "RenamedUser", nickname: "New nickname", mention_notifications_enabled: false})
    updated = UserQuery.find(user.id)
    audits = UserAuditQuery.new.user_id(user.id).results

    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    response.headers["Location"]?.should be_nil
    response.headers["HX-Push-Url"].should eq("false")
    document.xpath_node("//input[@name='user:login_name']").not_nil!["value"].should eq("RenamedUser")
    document.xpath_node("//main//section/header/a").not_nil!["href"].should eq("/users/RenamedUser/profile")
    document.xpath_node("//nav[@id='nav-user-panel']/a[1]").not_nil!["href"].should eq(Users::Show.with(login_name: admin.login_name).path)
    account_client(response).get("/users/#{admin.id}/edit").status_code.should eq(200)
    updated.login_name.should eq("RenamedUser")
    updated.nickname.should eq("New nickname")
    updated.mention_notifications_enabled.should be_false
    UserQuery.find(admin.id).login_name.should eq(admin.login_name)
    audits.size.should eq(2)
    audits.all? { |audit| audit.actor_id == admin.id }.should be_true

    history = client.get("/user_audits?user_id=#{user.id}")
    history.body.should contain("操作人：")
    history.body.should contain(admin.login_name)
    history.body.should contain("/users/RenamedUser/profile")
  end

  it "still validates format and uniqueness for administrator renames" do
    admin = UserFactory.create &.email("account-admin@example.com")
    user = UserFactory.create &.created_at(Time.utc - 30.days)
    client = account_sign_in(admin)

    {admin.login_name, "bad name"}.each do |login_name|
      response = client.put("/users/#{user.id}", user: {login_name: login_name})

      response.status_code.should eq(200)
      document = XML.parse_html(response.body)
      document.xpath_node("//form[@action='/users/#{user.id}']").should_not be_nil
      document.xpath_node("//input[@name='user:login_name']").not_nil!["value"].should eq(login_name)
      UserQuery.find(user.id).login_name.should eq(user.login_name)
    end

    UserAuditQuery.new.user_id(user.id).any?.should be_false
  end

  it "renders the updated editor and navbar directly after saving a profile" do
    user = UserFactory.create
    client = account_sign_in(user)
    profile = client.get(Users::Show.with(login_name: user.login_name).path)
    response = client.get("/users/#{user.id}/edit")
    document = XML.parse_html(response.body)

    profile.body.should contain("/users/#{user.id}/edit")
    response.status_code.should eq(200)
    document.xpath_node("//form[@action='/users/#{user.id}']").should_not be_nil

    response = client.put(
      "/users/#{user.id}",
      user: {nickname: "Updated nickname", avatar: "https://example.com/updated.png"}
    )
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    response.headers["Location"]?.should be_nil
    response.headers["HX-Push-Url"].should eq("false")
    document.xpath_node("//input[@name='user:nickname']").not_nil!["value"].should eq("Updated nickname")
    document.xpath_node("//nav[@id='nav-user-panel']").not_nil!.content.should contain("Updated nickname")
    document.xpath_node("//nav[@id='nav-user-panel']//img").not_nil!["src"].should eq("https://example.com/updated.png")
    document.xpath_node("//figure//img").not_nil!["src"].should eq("https://example.com/updated.png")
    response.body.should contain(Rosetta.find("users.update.profile_updated").t)
    UserQuery.find(user.id).nickname.should eq("Updated nickname")
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::ProfileChanged).first.actor_id.should eq(user.id)

    account_client(response).get("/users/#{user.id}/edit").body.should_not contain(Rosetta.find("users.update.profile_updated").t)
  end

  it "preserves the original return path across repeated validation failures" do
    user = UserFactory.create
    client = account_sign_in(user)
    source = "/forum?page=3"
    client.headers(Referer: "#{Lucky::RouteHelper.settings.base_uri}#{source}")
    response = client.get("/users/#{user.id}/edit")
    document = XML.parse_html(response.body)

    document.xpath_node("//input[@name='return_to']").not_nil!["value"].should eq(source)
    document.xpath_node("//form//a").not_nil!["href"].should eq(source)
    document.xpath_node("//main//section/header/a").not_nil!["href"].should eq(Users::Show.with(login_name: user.login_name).path)

    client.headers(Referer: "#{Lucky::RouteHelper.settings.base_uri}/users/#{user.id}/edit")
    2.times do
      response = client.put("/users/#{user.id}", return_to: source, user: {login_name: "bad name"})
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node("//input[@name='return_to']").not_nil!["value"].should eq(source)
      document.xpath_node("//form//a").not_nil!["href"].should eq(source)
    end

    response = client.put("/users/#{user.id}", return_to: source, user: {nickname: "Updated nickname"})

    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//input[@name='return_to']").not_nil!["value"].should eq(source)
    document.xpath_node("//form//a").not_nil!["href"].should eq(source)
  end

  it "falls back to the target profile for missing or unsafe return paths" do
    admin = UserFactory.create &.email("account-admin@example.com")
    user = UserFactory.create
    client = account_sign_in(admin)
    profile_path = Users::Show.with(login_name: user.login_name).path
    edit_path = "/users/#{user.id}/edit"
    response = client.get(edit_path)

    XML.parse_html(response.body).xpath_node("//form//a").not_nil!["href"].should eq(profile_path)

    {"https://example.com//other.example/forum", "javascript:alert(1)", "/\\example.com"}.each do |source|
      response = client.put("/users/#{user.id}", return_to: source, user: {login_name: "bad name"})
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_node("//input[@name='return_to']").not_nil!["value"].should eq(profile_path)
      document.xpath_node("//form//a").not_nil!["href"].should eq(profile_path)
    end
  end

  it "requires guests to sign in before editing or saving a profile" do
    user = UserFactory.create
    client = ApiClient.new

    client.get("/users/#{user.id}/edit").headers["Location"].should contain("/sign_in")
    client.put("/users/#{user.id}", user: {nickname: "Forged"}).headers["Location"].should contain("/sign_in")
    UserQuery.find(user.id).nickname.should eq(user.nickname)
  end

  it "blocks normal users from editing other accounts and removing passwords" do
    user = UserFactory.create
    target = UserFactory.create
    client = account_sign_in(user)

    client.get("/users/#{target.id}/edit").status_code.should eq(404)
    client.put("/users/#{target.id}", user: {nickname: "Forged"}).status_code.should eq(404)
    client.delete("/admin/users/#{target.id}/remove_password").status_code.should eq(404)
    UserQuery.find(target.id).nickname.should eq(target.nickname)
    UserQuery.find(target.id).encrypted_password.should eq(target.encrypted_password)
    UserAuditQuery.new.user_id(target.id).any?.should be_false
    client.get(Users::Show.with(login_name: target.login_name).path).body.should_not contain("/users/#{target.id}/edit")
    client.get("/users/#{user.id}/edit").body.should_not contain("/remove_password")
  end

  it "does not accept actor IDs or session versions from a profile form" do
    admin = UserFactory.create &.email("account-admin@example.com")
    user = UserFactory.create &.created_at(Time.utc - 30.days)
    client = account_sign_in(user)
    response = client.put("/users/#{user.id}", user: {login_name: "ForgedLogin", actor_id: admin.id, session_version: "forged"})

    response.body.should contain("仅能在注册后 7 天内修改")
    UserQuery.find(user.id).login_name.should eq(user.login_name)
    UserQuery.find(user.id).session_version.should eq(user.session_version)

    client.put("/users/#{user.id}", user: {nickname: "Updated", actor_id: admin.id})
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::ProfileChanged).first.actor_id.should eq(user.id)
  end

  it "keeps the password-changing browser signed in but revokes other browsers and API tokens" do
    user = UserFactory.create
    editor = account_sign_in(user)
    other = account_sign_in(user)
    api = ApiClient.auth(user)
    response = editor.put("/users/#{user.id}", user: {password: "new-password", password_confirmation: "new-password"})
    updated = UserQuery.find(user.id)

    document = XML.parse_html(response.body)
    audit = UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::PasswordChanged).first

    response.status_code.should eq(200)
    document.xpath_node("//input[@name='user:password']").not_nil!["value"]?.to_s.should be_empty
    document.xpath_node("//input[@name='user:password_confirmation']").not_nil!["value"]?.to_s.should be_empty
    document.xpath_node("//form//p/time").not_nil!["datetime"].should eq(audit.created_at.to_rfc3339)
    updated.session_version.should_not eq(user.session_version)
    account_client(response).get("/users/#{user.id}/edit").status_code.should eq(200)
    other.get("/users/#{user.id}/edit").headers["Location"].should contain("/sign_in")
    api.get("/api/me").status_code.should eq(401)
    ApiClient.auth(updated).get("/api/me").status_code.should eq(200)
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::PasswordChanged).first.actor_id.should eq(user.id)
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::PasswordSignedIn).select_count.should eq(2)
  end

  it "does not revoke sessions for unrelated changes, blank passwords or failed saves" do
    user = UserFactory.create
    client = account_sign_in(user)

    response = client.put("/users/#{user.id}", user: {nickname: "Updated", password: "", password_confirmation: ""})
    response.status_code.should eq(200)
    UserQuery.find(user.id).session_version.should eq(user.session_version)
    client.get("/users/#{user.id}/edit").status_code.should eq(200)

    client.put("/users/#{user.id}", user: {password: "new-password", password_confirmation: "mismatch"})
    UserQuery.find(user.id).session_version.should eq(user.session_version)
    client.get("/users/#{user.id}/edit").status_code.should eq(200)
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::PasswordSignedIn).select_count.should eq(1)
  end

  it "keeps CSRF protection working when an expired login visits a public page" do
    user = UserFactory.create
    client = account_sign_in(user)
    original_page = client.get("/")
    token = XML.parse_html(original_page.body).xpath_node("//meta[@name='csrf-token']").not_nil!["content"]

    UpdateUser.update!(user, password: "new-password", password_confirmation: "new-password")

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: true) do
      response = client.get("/")

      response.status_code.should eq(200)
      XML.parse_html(response.body).xpath_node("//meta[@name='csrf-token']").not_nil!["content"].should eq(token)

      cookies = HTTP::Cookies.from_server_headers(response.headers)
      session = Lucky::Session.from_cookie_jar(Lucky::CookieJar.from_request_cookies(cookies))
      session.get?(Authentic.settings.sign_in_key).should be_nil
      session.get?(:session_version).should be_nil

      guest = account_client(response)
      guest.patch("/htmx/online_users").status_code.should eq(403)
      guest.headers("X-CSRF-TOKEN": token).patch("/htmx/online_users").status_code.should eq(200)
      account_client(response).get("/users/#{user.id}/edit").status_code.should eq(303)
    end
  end

  it "revokes the target's sessions, not the administrator's, when the admin changes a password" do
    admin = UserFactory.create &.email("account-admin@example.com")
    user = UserFactory.create
    admin_client = account_sign_in(admin)
    user_client = account_sign_in(user)
    response = admin_client.put("/users/#{user.id}", user: {password: "new-password", password_confirmation: "new-password"})

    response.status_code.should eq(200)
    user_client.get("/users/#{user.id}/edit").status_code.should eq(303)
    admin_client.get("/users/#{user.id}/edit").status_code.should eq(200)
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::PasswordChanged).first.actor_id.should eq(admin.id)
  end

  it "removes passwords with a separate event and does not revive older passwordless sessions" do
    admin = UserFactory.create &.email("account-admin@example.com")
    user = UserFactory.create
    client = account_sign_in(admin)
    old_client = account_sign_in(user)
    old_token = UserToken.generate(user)
    original_page = client.get("/users/#{user.id}/edit")

    XML.parse_html(original_page.body).xpath_node("//p[@id='user-password-status']").not_nil!.content.should contain("暂无密码修改记录")

    response = client.delete("/admin/users/#{user.id}/remove_password")
    removed = UserQuery.find(user.id)
    audit = UserAuditQuery.new.user_id(user.id).id.desc_order.first
    passwordless_token = UserToken.generate(removed)
    document = XML.parse_html(response.body)
    status = document.xpath_node("//p[@id='user-password-status']").not_nil!
    flash = document.xpath_node("//hx-partial[@hx-target='#page-flash'][@hx-swap='innerHTML']").not_nil!

    response.status_code.should eq(200)
    response.headers["Location"]?.should be_nil
    flash.content.should contain(Rosetta.find("admin.users.remove_password.password_removed").t)
    status.xpath_node("./time").not_nil!["datetime"].should eq(audit.created_at.to_rfc3339)
    status.content.should_not contain("暂无密码修改记录")
    status.xpath_node("./button").should be_nil
    document.xpath_node("//form | //input | //main").should be_nil
    removed.encrypted_password.should be_nil
    audit.kind.should eq(UserAudit::Kind::PasswordRemoved)
    audit.actor_id.should eq(admin.id)
    UserAuditQuery.new.user_id(user.id).latest_password_change_at.should eq(audit.created_at)
    old_client.get("/users/#{user.id}/edit").status_code.should eq(303)
    UserToken.decode_user_id(old_token).should be_nil
    client.get("/users/#{user.id}/edit").body.should_not contain("/remove_password")

    version = removed.session_version
    response = client.delete("/admin/users/#{user.id}/remove_password")

    response.status_code.should eq(200)
    response.body.should contain(Rosetta.find("admin.users.remove_password.password_removed").t)
    UserQuery.find(user.id).session_version.should eq(version)
    UserAuditQuery.new.user_id(user.id).kind(UserAudit::Kind::PasswordRemoved).select_count.should eq(1)

    user = ResetPassword.update!(removed, password: "password", password_confirmation: "password")
    client.delete("/admin/users/#{user.id}/remove_password")

    UserQuery.find(user.id).session_version.should_not eq(version)
    UserToken.decode_user_id(passwordless_token).should be_nil
    client.get("/users/#{user.id}/edit").status_code.should eq(200)
  end

  it "keeps the current administrator signed in after removing their own password" do
    admin = UserFactory.create &.email("account-admin@example.com")
    editor = account_sign_in(admin)
    other = account_sign_in(admin)
    token = UserToken.generate(admin)
    response = editor.delete("/admin/users/#{admin.id}/remove_password")

    response.status_code.should eq(200)
    response.headers["Location"]?.should be_nil
    UserQuery.find(admin.id).encrypted_password.should be_nil
    account_client(response).get("/users/#{admin.id}/edit").status_code.should eq(200)
    other.get("/users/#{admin.id}/edit").status_code.should eq(303)
    UserToken.decode_user_id(token).should be_nil
  end

  it "rejects password resets without an existing account" do
    users_count = UserQuery.new.select_count
    events_count = UserAuditQuery.new.select_count

    ResetPassword.create(
      email: "reset-without-account@example.com",
      login_name: "ResetWithoutAccount",
      nickname: "Reset without account",
      password: "new-password",
      password_confirmation: "new-password"
    ) do |operation, user|
      operation.saved?.should be_false
      operation.errors[:password].should contain(Rosetta.find("validations.account_unavailable").t)
      user.should be_nil
    end

    UserQuery.new.select_count.should eq(users_count)
    UserAuditQuery.new.select_count.should eq(events_count)
  end

  it "also revokes sessions on password reset and common save operations" do
    user = UserFactory.create
    client = account_sign_in(user)
    token = UserToken.generate(user)

    user = ResetPassword.update!(user, password: "new-password", password_confirmation: "new-password")

    client.get("/users/#{user.id}/edit").status_code.should eq(303)
    UserToken.decode_user_id(token).should be_nil
    token = UserToken.generate(user)
    User::SaveOperation.update!(user, encrypted_password: Authentic.generate_encrypted_password("other-password"))
    UserToken.decode_user_id(token).should be_nil
  end

  it "rolls back password, version and event together" do
    user = UserFactory.create
    token = UserToken.generate(user)

    AppDatabase.transaction do
      UpdateUser.update!(user, password: "new-password", password_confirmation: "new-password")
      AppDatabase.rollback
    end

    reloaded = UserQuery.find(user.id)
    reloaded.encrypted_password.should eq(user.encrypted_password)
    reloaded.session_version.should eq(user.session_version)
    UserAuditQuery.new.user_id(user.id).any?.should be_false
    UserToken.decode_user_id(token).should eq(user.id)
  end
end
