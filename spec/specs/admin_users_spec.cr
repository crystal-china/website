require "../spec_helper"

describe "Admin users" do
  around_each do |example|
    previous_emails = User::SUPER_ADMIN_EMAILS.dup
    User::SUPER_ADMIN_EMAILS.replace(["users-admin@example.com"])

    example.run
  ensure
    if previous_emails
      User::SUPER_ADMIN_EMAILS.replace(previous_emails)
    end
  end

  it "requires sign-in and rejects non-administrators" do
    user = UserFactory.create
    response = ApiClient.new.get("/admin/users")

    response.status_code.should eq(303)
    response.headers["Location"].should eq(SignIns::New.path)
    ApiClient.new.headers("HX-Request-Type": "partial").get("/admin/users").status_code.should eq(401)
    ApiClient.new.get("/admin/users?backdoor_user_id=#{user.id}").status_code.should eq(404)
  end

  it "shows translated user information and links to existing management pages" do
    admin = UserFactory.create &.email("users-admin@example.com")
    user = UserFactory.create &.nickname("Managed member").last_active_at(Time.utc - 5.minutes)

    {
      "zh-CN" => {"用户", "电子邮件", "注册时间", "最后活跃于", "操作", "登录名、昵称或邮箱", "编辑", "账户记录"},
      "en"    => {"Users", "Email", "Registered", "Last active", "Actions", "Login name, nickname or email", "Edit", "Account history"},
    }.each do |locale, labels|
      response = ApiClient.new.get("/admin/users?backdoor_user_id=#{admin.id}&locale=#{locale}")
      document = XML.parse_html(response.body)
      form = document.xpath_node("//main//form").not_nil!
      input = form.xpath_node(".//input[@name='q']").not_nil!
      profile_path = Users::Show.with(login_name: user.login_name).path
      row = document.xpath_node("//tbody/tr[td//a[@href='#{profile_path}']]").not_nil!
      sidebar_link = document.xpath_node("//main//aside//a[@href='/admin/users']").not_nil!

      response.status_code.should eq(200)
      response.body.should contain("<!DOCTYPE")
      document.xpath_nodes("//thead/tr/th").map(&.content).should eq(labels[0..4].to_a)
      form["action"].should eq("/admin/users")
      form["method"].should eq("get")
      input["placeholder"].should eq(labels[5])
      sidebar_link["class"].should contain("bg-gray-900")
      row.content.should contain(user.nickname)
      row.content.should contain("@#{user.login_name}")
      row.xpath_node("./td[2]").not_nil!.content.should eq(user.email)
      row.xpath_node("./td[3]/time").not_nil!["datetime"].should eq(user.created_at.to_rfc3339)
      row.xpath_node("./td[4]/time").not_nil!["datetime"].should eq(user.last_active_at.not_nil!.to_rfc3339)
      edit = row.xpath_node(".//a[@href='#{Users::Edit.with(id: user.id).path}']").not_nil!

      edit.content.strip.should be_empty
      edit["title"].should eq(labels[6])
      edit.xpath_node("./img").not_nil!["alt"].should eq(labels[6])
      row.xpath_node(".//a[@href='#{UserAudits::Index.with(user_id: user.id).path}']").not_nil!.content.should eq(labels[7])
      row.xpath_nodes("./td[last()]/div/a").size.should eq(2)
      row.xpath_nodes(".//button").size.should eq(3)
      row.xpath_node(".//button[contains(@hx-post, '/role?role=admin')]").should_not be_nil
      row.xpath_node(".//button[contains(@hx-post, '/ban?banned=true')]").should_not be_nil
      row.xpath_node(".//button[@hx-delete='/admin/users/#{user.id}']").should_not be_nil
      row.xpath_nodes(".//form").should be_empty
    end
  end

  it "searches login names, nicknames and emails without case sensitivity and keeps the search input" do
    admin = UserFactory.create &.email("users-admin@example.com")
    by_login = UserFactory.create &.login_name("FindByLogin")
    by_nickname = UserFactory.create &.nickname("搜索昵称")
    by_email = UserFactory.create &.email("emailtarget@example.com")

    {
      " findbylogin "  => by_login,
      " @FINDBYLOGIN " => by_login,
      "搜索昵称"           => by_nickname,
      "EMAILTARGET"    => by_email,
    }.each do |keyword, user|
      response = ApiClient.new.get("/admin/users?q=#{URI.encode_www_form(keyword)}&backdoor_user_id=#{admin.id}")
      document = XML.parse_html(response.body)
      rows = document.xpath_nodes("//tbody/tr")

      response.status_code.should eq(200)
      rows.size.should eq(1)
      rows.first.xpath_node(".//a[@href='#{Users::Show.with(login_name: user.login_name).path}']").should_not be_nil
      document.xpath_node("//input[@name='q']").not_nil!["value"].should eq(keyword.strip)
    end

    response = ApiClient.new.get("/admin/users?q=no-matching-user&backdoor_user_id=#{admin.id}&locale=en")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//main").not_nil!.content.should contain("No matching users.")
    document.xpath_node("//table").should be_nil
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("no-matching-user")
  end

  it "removes one leading at-sign only for login-name matching" do
    admin = UserFactory.create &.email("users-admin@example.com")
    by_login = UserFactory.create &.login_name("HandleTarget")
    by_nickname = UserFactory.create &.nickname("Contact @HandleTarget")
    by_email = UserFactory.create &.email("person@handletarget.example")

    UserFactory.create &.nickname("HandleTarget").email("handletarget@example.com")

    {
      "@HandleTarget"               => [by_login, by_nickname, by_email],
      "person@handletarget.example" => [by_email],
      "@@HandleTarget"              => [] of User,
      "@HandleTarget%"              => [] of User,
    }.each do |keyword, expected|
      response = ApiClient.new.get("/admin/users?q=#{URI.encode_www_form(keyword)}&backdoor_user_id=#{admin.id}")
      document = XML.parse_html(response.body)
      profile_paths = document.xpath_nodes("//tbody/tr/td[1]/a").map(&.["href"])

      response.status_code.should eq(200)
      profile_paths.sort.should eq(expected.map { |user| Users::Show.with(login_name: user.login_name).path }.sort)
      document.xpath_node("//input[@name='q']").not_nil!["value"].should eq(keyword)
    end
  end

  it "treats LIKE wildcard characters and backslashes as literal search text" do
    admin = UserFactory.create &.email("users-admin@example.com")
    percent = UserFactory.create &.nickname("100% member")
    underscore = UserFactory.create &.nickname("under_score")
    backslash = UserFactory.create &.nickname("back\\slash")

    UserFactory.create &.nickname("100X member underXscore backslash")

    {"%" => percent, "_" => underscore, "\\" => backslash}.each do |keyword, user|
      response = ApiClient.new.get("/admin/users?q=#{URI.encode_www_form(keyword)}&backdoor_user_id=#{admin.id}")
      rows = XML.parse_html(response.body).xpath_nodes("//tbody/tr")

      response.status_code.should eq(200)
      rows.size.should eq(1)
      rows.first.xpath_node(".//a[@href='#{Users::Show.with(login_name: user.login_name).path}']").should_not be_nil
    end
  end

  it "paginates newest users first and preserves the search when changing pages" do
    admin = UserFactory.create &.email("users-admin@example.com")
    users = Array.new(App::DEFAULT_PER_PAGE + 1) do |index|
      UserFactory.create &.nickname("Page member #{index}")
    end
    response = ApiClient.new.get("/admin/users?q=Page%20member&backdoor_user_id=#{admin.id}&locale=en")
    document = XML.parse_html(response.body)
    rows = document.xpath_nodes("//tbody/tr")
    profile_paths = rows.map { |row| row.xpath_node("./td[1]/a").not_nil!["href"] }
    next_path = document.xpath_node("//main//nav/a[contains(@href, 'page=2')]").not_nil!["href"]

    response.status_code.should eq(200)
    rows.size.should eq(App::DEFAULT_PER_PAGE)
    profile_paths.should eq(users.reverse.first(App::DEFAULT_PER_PAGE).map { |user| Users::Show.with(login_name: user.login_name).path })
    URI.parse(next_path).query_params["q"].should eq("Page member")

    response = ApiClient.new.get(next_path)
    document = XML.parse_html(response.body)
    rows = document.xpath_nodes("//tbody/tr")

    response.status_code.should eq(200)
    response.body.should contain("<!DOCTYPE")
    rows.size.should eq(1)
    rows.first.xpath_node(".//a[@href='#{Users::Show.with(login_name: users.first.login_name).path}']").should_not be_nil
    document.xpath_node("//input[@name='q']").not_nil!["value"].should eq("Page member")
    document.xpath_node("//main//nav/a[contains(@href, 'page=1')]").should_not be_nil
  end

  it "does not show last activity for hidden users or users without recorded activity" do
    admin = UserFactory.create &.email("users-admin@example.com")
    hidden = UserFactory.create &.hide_online_status(true).last_active_at(Time.utc)
    inactive = UserFactory.create
    response = ApiClient.new.get("/admin/users?backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)

    {hidden, inactive}.each do |user|
      row = document.xpath_node("//tbody/tr[td//a[@href='#{Users::Show.with(login_name: user.login_name).path}']]").not_nil!

      row.xpath_node("./td[4]").not_nil!.content.should eq("-")
      row.xpath_node("./td[4]/time").should be_nil
    end
  end
end
