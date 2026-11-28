require "../spec_helper"

describe "Account history filters" do
  around_each do |example|
    previous_emails = User::SUPER_ADMIN_EMAILS.dup
    User::SUPER_ADMIN_EMAILS.replace(["audit-filter-admin@example.com"])

    example.run
  ensure
    if previous_emails
      User::SUPER_ADMIN_EMAILS.replace(previous_emails)
    end
  end

  it "renders a GET search form and all event types in both languages" do
    admin = UserFactory.create &.email("audit-filter-admin@example.com")

    {"zh-CN" => "所有事件", "en" => "All events"}.each do |locale, all_events|
      response = ApiClient.new.get("/user_audits?locale=#{locale}&backdoor_user_id=#{admin.id}")
      document = XML.parse_html(response.body)
      form = document.xpath_node("//main//form[@method='get']").not_nil!
      input = form.xpath_node(".//input[@type='search'][@name='login_name']").not_nil!

      response.status_code.should eq(200)
      form.parent.not_nil!.name.should eq("header")
      form.parent.not_nil!.xpath_node(".//p").should be_nil
      form.parent.not_nil!.parent.not_nil!["class"].should eq("app-panel w-full")
      form["action"].should eq("/user_audits")
      input["value"].should eq("")
      input["data-users-autocomplete-url"].should eq(Htmx::Users::Autocomplete.path)
      input.parent.not_nil!.xpath_node(".//div[@hidden][contains(@class, 'user-autocomplete-options')]").should_not be_nil
      form.xpath_node(".//select[@name='kind']/option[@value='']").not_nil!.content.should eq(all_events)
      form.xpath_nodes(".//select[@name='kind']/option").size.should eq(UserAudit::Kind.values.size + 1)
      form.xpath_node(".//input[@name='page']").should be_nil
      UserAudit::Kind.each do |kind|
        form.xpath_node(".//select/option[@value='#{kind.to_s.underscore}']").should_not be_nil
      end
    end
  end

  it "matches the account's complete login name case-insensitively, not its nickname or actor" do
    admin = UserFactory.create &.email("audit-filter-admin@example.com")
    user = UserFactory.create &.login_name("TargetUser").nickname("DisplayName")
    other = UserFactory.create &.login_name("OtherUser")
    SaveUserAudit.create!(user_id: user.id, actor_id: admin.id, kind: :oauth_signed_in, oauth_provider: "target-provider")
    SaveUserAudit.create!(user_id: other.id, actor_id: admin.id, kind: :oauth_signed_in, oauth_provider: "other-provider")

    response = ApiClient.new.get("/user_audits?login_name=%20tArGeTuSeR%20&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)
    rows = document.xpath_nodes("//main//ol/li")

    response.status_code.should eq(200)
    rows.size.should eq(1)
    rows.first.content.should contain("target-provider")
    rows.first.content.should_not contain("other-provider")
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq("tArGeTuSeR")

    {"Target", "DisplayName", admin.login_name, "missing-user", "TargetUser%27"}.each do |login_name|
      response = ApiClient.new.get("/user_audits?login_name=#{login_name}&backdoor_user_id=#{admin.id}")

      response.status_code.should eq(200)
      XML.parse_html(response.body).xpath_node("//main//ol").should be_nil
    end
  end

  it "filters every event type and keeps the selected option" do
    admin = UserFactory.create &.email("audit-filter-admin@example.com")
    labels = {
      UserAudit::Kind::ProfileChanged   => "修改昵称",
      UserAudit::Kind::PasswordChanged  => "修改密码",
      UserAudit::Kind::OauthSignedIn    => "通过 github 登录。",
      UserAudit::Kind::PasswordRemoved  => "移除本站密码",
      UserAudit::Kind::PasswordSignedIn => "密码登录",
      UserAudit::Kind::RoleChanged      => "修改管理员身份",
      UserAudit::Kind::Banned           => "封禁账号",
      UserAudit::Kind::Unbanned         => "解封账号",
      UserAudit::Kind::Deleted          => "删除账号",
    }
    UserAudit::Kind.each do |kind|
      SaveUserAudit.create!(
        user_id: admin.id,
        kind: kind,
        changed_column_name: kind.profile_changed? ? "nickname" : nil,
        from: kind.profile_changed? ? "旧昵称" : (kind.role_changed? ? "member" : nil),
        to: kind.profile_changed? ? "新昵称" : (kind.role_changed? ? "admin" : nil),
        oauth_provider: kind.oauth_signed_in? ? "github" : nil
      )
    end

    labels.each do |kind, label|
      value = kind.to_s.underscore
      response = ApiClient.new.get("/user_audits?kind=#{value}&backdoor_user_id=#{admin.id}")
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_nodes("//main//ol/li").size.should eq(1)
      document.xpath_node("//main//ol/li//h2").not_nil!.content.should eq(label)
      document.xpath_node("//select[@name='kind']/option[@selected]").not_nil!["value"].should eq(value)
    end

    response = ApiClient.new.get("/user_audits?kind=&backdoor_user_id=#{admin.id}")
    XML.parse_html(response.body).xpath_nodes("//main//ol/li").size.should eq(UserAudit::Kind.values.size)
    ApiClient.new.get("/user_audits?kind=unknown&backdoor_user_id=#{admin.id}").status_code.should eq(400)
  end

  it "combines both filters and retains them on pagination without adding page to the form" do
    admin = UserFactory.create &.email("audit-filter-admin@example.com")
    user = UserFactory.create &.login_name("TargetUser")
    11.times do
      SaveUserAudit.create!(user_id: user.id, kind: :password_signed_in)
    end
    SaveUserAudit.create!(user_id: user.id, kind: :oauth_signed_in, oauth_provider: "excluded-provider")
    SaveUserAudit.create!(user_id: admin.id, kind: :password_signed_in)
    response = ApiClient.new.get("/user_audits?login_name=targetuser&kind=password_signed_in&backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)
    next_path = document.xpath_node("//main//nav/a[.='下一页']").not_nil!["href"]
    query_params = URI.parse(next_path).query_params
    reserved_height = document.xpath_node("//section[@id='user-audits-list']").not_nil!["style"]

    response.status_code.should eq(200)
    reserved_height.should eq("min-height: #{App::SMALL_PER_PAGE * 3 + 5}rem")
    document.xpath_nodes("//main//ol/li").size.should eq(10)
    response.body.should_not contain("excluded-provider")
    query_params["login_name"].should eq("targetuser")
    query_params["kind"].should eq("password_signed_in")
    query_params["page"].should eq("2")

    response = ApiClient.new.get(next_path)
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_nodes("//main//ol/li").size.should eq(1)
    document.xpath_node("//section[@id='user-audits-list']").not_nil!["style"].should eq(reserved_height)
    document.xpath_node("//input[@name='login_name']").not_nil!["value"].should eq("targetuser")
    document.xpath_node("//select/option[@selected]").not_nil!["value"].should eq("password_signed_in")
    document.xpath_node("//main//form//input[@name='page']").should be_nil

    response = ApiClient.new.headers("HX-Request-Type": "partial").get(next_path)
    document = XML.parse_html(response.body)
    list = document.xpath_node("//section[@id='user-audits-list']").not_nil!
    pagination_container = list.xpath_node("./div[nav]").not_nil!

    response.status_code.should eq(200)
    response.body.should_not contain("<!DOCTYPE")
    document.xpath_node("//header | //footer | //form").should be_nil
    list.xpath_nodes("./ol/li").size.should eq(1)
    list["style"].should eq(reserved_height)
    list["class"].split.should contain("flex")
    list["class"].split.should contain("flex-col")
    list.xpath_node(".//*[@id='user-audits-scroll']").should be_nil
    list.content.should contain(user.nickname)
    pagination_container["hx-target:inherited"].should eq("#user-audits-list")
    pagination_container["hx-swap:inherited"].should eq("outerHTML show:top showTarget:body")
    pagination_container["hx-sync:inherited"].should eq("#user-audits-list:replace")
    pagination_container["class"].split.should contain("mt-auto")
    list["hx-target:inherited"]?.should be_nil
    previous_path = pagination_container.xpath_node("./nav/a").not_nil!["href"]
    URI.parse(previous_path).query_params["login_name"].should eq("targetuser")
    URI.parse(previous_path).query_params["kind"].should eq("password_signed_in")
    URI.parse(previous_path).query_params["page"].should eq("1")
  end

  it "keeps direct visits and history restores as full pages" do
    user = UserFactory.create
    path = "/user_audits?page=2&backdoor_user_id=#{user.id}"

    {
      ApiClient.new,
      ApiClient.new.headers("HX-Request-Type": "full", "HX-History-Restore-Request": "true"),
    }.each do |client|
      response = client.get(path)
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      response.body.should contain("<!DOCTYPE")
      document.xpath_node("//main//section[@id='user-audits-list']").should_not be_nil
      document.xpath_node("//*[@id='user-audits-scroll']").should be_nil
    end
  end

  it "keeps personal-history permissions on partial requests, including empty results" do
    user = UserFactory.create
    other = UserFactory.create
    client = ApiClient.new.headers("HX-Request-Type": "partial")
    response = client.get("/user_audits?backdoor_user_id=#{user.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//section[@id='user-audits-list']").not_nil!["style"].should eq("min-height: #{App::SMALL_PER_PAGE * 3 + 5}rem")
    document.xpath_node("//section//ol | //section//nav").should be_nil
    document.xpath_node("//main | //header | //footer").should be_nil
    client.get("/user_audits?user_id=#{other.id}&backdoor_user_id=#{user.id}").status_code.should eq(403)
    client.get("/user_audits").status_code.should eq(401)
  end

  it "does not apply site-wide filters to personal histories or expose them to ordinary users" do
    admin = UserFactory.create &.email("audit-filter-admin@example.com")
    user = UserFactory.create
    other = UserFactory.create
    SaveUserAudit.create!(user_id: user.id, kind: :oauth_signed_in, oauth_provider: "own-provider")
    SaveUserAudit.create!(user_id: other.id, kind: :password_changed)

    {
      "/user_audits?backdoor_user_id=#{user.id}",
      "/user_audits?backdoor_user_id=#{admin.id}&user_id=#{user.id}",
    }.each do |path|
      response = ApiClient.new.get("#{path}&login_name=#{other.login_name}&kind=password_changed")
      document = XML.parse_html(response.body)

      response.status_code.should eq(200)
      document.xpath_nodes("//main//ol/li").size.should eq(1)
      document.xpath_node("//main//ol/li").not_nil!.content.should contain("own-provider")
      document.xpath_node("//main//form[@method='get']").should be_nil
      document.xpath_node("//main//aside").should be_nil
    end

    ApiClient.new.get("/user_audits?kind=unknown&backdoor_user_id=#{user.id}").status_code.should eq(200)
  end
end
