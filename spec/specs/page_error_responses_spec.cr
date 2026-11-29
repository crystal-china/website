require "../spec_helper"

describe "Page error responses" do
  it "localizes missing and invalid parameter errors while preserving 400 and 422 statuses" do
    user = UserFactory.create
    paths = {
      "/htmx/comments/new?backdoor_user_id=#{user.id}" => 400,
      "/forum?following=abc"                           => 422,
    }

    Lucky::ErrorHandler.temp_config(show_debug_output: false) do
      {"en" => "Invalid request. Please check it and try again.", "zh-CN" => "请求有误，请检查后重试。"}.each do |locale, message|
        paths.each do |path, status|
          response = ApiClient.new.get("#{path}&locale=#{locale}")
          document = XML.parse_html(response.body)

          response.status_code.should eq(status)
          document.xpath_node("//html").not_nil!["lang"].should eq(locale)
          document.xpath_node("//h1").not_nil!.content.should eq(message)
          document.xpath_node("//h2").not_nil!.content.should eq(status.to_s)
        end
      end
    end
  end

  it "preserves parameter error messages and statuses in JSON responses" do
    user = UserFactory.create
    requests = {
      "/htmx/comments/new?backdoor_user_id=#{user.id}" => {400, "Missing parameter: 'id'"},
      "/forum?following=abc"                           => {422, "Required param 'following' with value 'abc' couldn't be parsed to a 'Bool'"},
    }

    Lucky::ErrorHandler.temp_config(show_debug_output: false) do
      requests.each do |path, (status, message)|
        response = ApiClient.new.headers(Accept: "application/json").get(path)
        body = JSON.parse(response.body)

        response.status_code.should eq(status)
        response.headers["Content-Type"].should contain("application/json")
        body["message"].as_s.should eq(message)
        body["param"].should eq(nil)
        body["details"].should eq(nil)
      end
    end
  end

  it "renders localized 404 pages for restricted admin, settings and user-edit pages" do
    member = UserFactory.create
    admin = UserFactory.create &.role(:admin)
    other = UserFactory.create
    paths = {
      "/admin"                  => member.id,
      "/admin/settings"         => admin.id,
      "/users/#{other.id}/edit" => member.id,
    }

    {"en" => "Sorry, we couldn't find that page.", "zh-CN" => "抱歉，找不到这个页面。"}.each do |locale, message|
      paths.each do |path, actor_id|
        response = ApiClient.new.get("#{path}?backdoor_user_id=#{actor_id}&locale=#{locale}")
        document = XML.parse_html(response.body)

        response.status_code.should eq(404)
        response.headers["Content-Type"].should contain("text/html")
        document.xpath_node("//html").not_nil!["lang"].should eq(locale)
        document.xpath_node("//h1").not_nil!.content.should eq(message)
        document.xpath_node("//h2").not_nil!.content.should eq("404")
      end
    end

    {
      ApiClient.new.headers("HX-Request-Type": "partial"),
      ApiClient.new.headers("HX-Request-Type": "full"),
      ApiClient.new.headers("HX-Request": "true"),
    }.each do |client|
      paths.each do |path, actor_id|
        response = client.get("#{path}?backdoor_user_id=#{actor_id}")

        response.status_code.should eq(404)
        response.body.should be_empty
      end
    end
  end

  it "renders a localized 403 page when another user opens a topic's editor" do
    author = UserFactory.create
    visitor = UserFactory.create
    node = SaveNode.create!(name: "Errors", slug: "page-errors", summary: "Errors", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: author.id, node_id: node.id, title: "Protected topic", content: "Body")

    {"en" => "You do not have permission to perform this action.", "zh-CN" => "你没有执行此操作的权限。"}.each do |locale, message|
      response = ApiClient.new.get("/forum/#{topic.id}/edit?backdoor_user_id=#{visitor.id}&locale=#{locale}")
      document = XML.parse_html(response.body)

      response.status_code.should eq(403)
      response.headers["Content-Type"].should contain("text/html")
      document.xpath_node("//html").not_nil!["lang"].should eq(locale)
      document.xpath_node("//h1").not_nil!.content.should eq(message)
      document.xpath_node("//h2").not_nil!.content.should eq("403")
    end
  end

  it "renders a 403 page for another user's account history" do
    user = UserFactory.create
    other = UserFactory.create
    response = ApiClient.new.get("/user_audits?user_id=#{other.id}&backdoor_user_id=#{user.id}&locale=en")

    response.status_code.should eq(403)
    XML.parse_html(response.body).xpath_node("//h1").not_nil!.content.should eq("You do not have permission to perform this action.")
  end

  it "renders 400 pages for invalid account-history and trash filters" do
    admin = UserFactory.create &.role(:admin)

    {"/user_audits?kind=invalid", "/admin/trash?kind=invalid"}.each do |path|
      response = ApiClient.new.get("#{path}&backdoor_user_id=#{admin.id}&locale=en")

      response.status_code.should eq(400)
      XML.parse_html(response.body).xpath_node("//h1").not_nil!.content.should eq("Invalid request. Please check it and try again.")
    end
  end

  it "renders a 400 page when an OAuth callback has no matching state" do
    response = ApiClient.new.get("/multi_auth/github/callback?state=invalid&locale=en")

    response.status_code.should eq(400)
    XML.parse_html(response.body).xpath_node("//h1").not_nil!.content.should eq("Invalid request. Please check it and try again.")
  end

  it "renders invalid-locale errors before sign-in without looking up a current user" do
    response = ApiClient.new.get("/user_audits?locale=invalid")
    document = XML.parse_html(response.body)

    response.status_code.should eq(400)
    document.xpath_node("//html").not_nil!["lang"].should eq(Rosetta.default_locale)
    document.xpath_node("//h1").not_nil!.content.should eq("请求有误，请检查后重试。")
  end

  it "keeps empty error responses for both HTMX request headers" do
    user = UserFactory.create
    other = UserFactory.create

    {
      ApiClient.new.headers("HX-Request-Type": "partial"),
      ApiClient.new.headers("HX-Request-Type": "full"),
      ApiClient.new.headers("HX-Request": "true"),
    }.each do |client|
      response = client.get("/user_audits?user_id=#{other.id}&backdoor_user_id=#{user.id}")

      response.status_code.should eq(403)
      response.body.should be_empty

      response = client.get("/sign_in?locale=invalid")

      response.status_code.should eq(400)
      response.body.should be_empty
    end
  end

  it "keeps empty errors for JSON and non-GET requests" do
    response = ApiClient.new.get("/api/me?locale=invalid")

    response.status_code.should eq(400)
    response.body.should be_empty

    user = UserFactory.create
    other = UserFactory.create
    response = ApiClient.new.headers(Accept: "application/json").get("/user_audits?user_id=#{other.id}&backdoor_user_id=#{user.id}")

    response.status_code.should eq(403)
    response.body.should be_empty

    response = ApiClient.new.post("/sign_in?locale=invalid")

    response.status_code.should eq(400)
    response.body.should be_empty
  end
end
