require "../../spec_helper"
require "file_utils"

# 请求仍提交 HTTP 地址；测试只把实际克隆目标换成本地仓库，不访问 GitHub。
module DocRepository
  class_property setup_spec_remote : String? = nil

  def self.clone(*, url : String) : Nil
    previous_def(url: setup_spec_remote || url)
  end
end

private def setup_spec_remote(*, include_home : Bool = true) : String
  directory = File.join(Dir.current, "remote")
  repository = Agate::Repository.init(directory) do |options|
    options.mkpath = true
    options.initial_head = "documentation"
  end

  begin
    File.write(File.join(directory, "navigation.yml"), "- path: /docs/index\n  title: Cloned docs\n")
    File.write(File.join(directory, "index.md"), "# Cloned document\n") if include_home
    index = repository.index
    index.add("navigation.yml")
    index.add("index.md") if include_home
    index.write
    tree = Agate::Tree.lookup(repository, index.write_tree)
    author = Agate::Signature.create("Docs Test", "docs@example.com", Time.utc)
    Agate::Commit.create(repository, "Initial docs", tree, author, author)
  ensure
    repository.close
  end

  "file://#{directory}"
end

private def follow_doc_setup(response : HTTP::Client::Response, user : User, locale : String = "en") : HTTP::Client::Response
  headers = HTTP::Headers.new
  HTTP::Cookies.from_server_headers(response.headers).add_request_headers(headers)
  ApiClient.new.headers(Cookie: headers["Cookie"]).get("#{response.headers["Location"]}?backdoor_user_id=#{user.id}&locale=#{locale}")
end

describe "Documentation repository setup" do
  around_each do |example|
    previous_email = User.super_admin_email
    User.super_admin_email = "docs-admin@example.com"
    directory = File.tempname("doc-setup")
    Dir.mkdir(directory)

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      Dir.cd(directory) do
        Dir.mkdir("public")
        example.run
      end
    end
  ensure
    DocRepository.setup_spec_remote = nil
    User.super_admin_email = previous_email if previous_email
    FileUtils.rm_r(directory) if directory && Dir.exists?(directory)
    DocNavigation.load
  end

  it "shows a public guide and gives only the super administrator the save-and-clone form" do
    super_admin = UserFactory.create &.email("docs-admin@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)

    {"en", "zh-CN"}.each do |locale|
      guide_file = locale == "en" ? "documentation-repository.md" : "文档仓库.md"
      guide_url = "https://github.com/crystal-china/website/blob/master/docs/#{URI.encode_path(guide_file)}"

      {nil, admin.id, super_admin.id}.each do |id|
        path = "/docs/index?locale=#{locale}"
        path += "&backdoor_user_id=#{id}" if id
        response = ApiClient.new.get(path)
        document = XML.parse_html(response.body)

        response.status_code.should eq(200)
        document.xpath_node("//a[@href='#{guide_url}']").should_not be_nil
        form = document.xpath_node("//form[@action='/admin/docs']")
        if id == super_admin.id
          form.not_nil!.xpath_node(".//input[@name='space:docs_repository_url']").not_nil!["value"].should eq(Space::DEFAULT_DOCS_REPOSITORY_URL)
          form.not_nil!.content.should contain(locale == "en" ? "Save and clone" : "保存并克隆")
          form.not_nil!["hx-disable"].should eq("find button[type=submit]")
          form.not_nil!.xpath_node(".//button[@type='submit']/span[@role='status']").not_nil!.content.should eq(locale == "en" ? "Cloning..." : "正在克隆...")
        else
          form.should be_nil
        end
        document.xpath_node("//form[@action='/admin/docs/sync']").should be_nil
      end
    end

    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should be_nil
    Dir.exists?("public/markdowns").should be_false
  end

  it "saves only the URL and clones the remote default branch in one submission" do
    super_admin = UserFactory.create &.email("docs-admin@example.com")
    DocRepository.setup_spec_remote = setup_spec_remote

    response = ApiClient.new.post(
      "/admin/docs?backdoor_user_id=#{super_admin.id}&locale=en",
      space: {docs_repository_url: " https://example.com/docs.git ", name: "must-not-change"}
    )

    response.status_code.should eq(302)
    space = Space::BaseQuery.find(Space::DEFAULT_ID)
    space.docs_repository_url.should eq("https://example.com/docs.git")
    space.name.should eq("Crystal 中文社区")
    File.read("public/markdowns/index.md").should eq("# Cloned document\n")
    Agate::Repository.open(MarkdownFile::ROOT) do |repository|
      repository.head.name.should eq("refs/heads/documentation")
    end
    follow_doc_setup(response, super_admin).body.should contain("Documentation repository cloned.")
  end

  it "keeps an explicitly empty URL empty and reports it without cloning" do
    super_admin = UserFactory.create &.email("docs-admin@example.com")
    DocRepository.setup_spec_remote = setup_spec_remote

    response = ApiClient.new.post(
      "/admin/docs?backdoor_user_id=#{super_admin.id}&locale=en",
      space: {docs_repository_url: " "}
    )

    response.status_code.should eq(302)
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should eq("")
    Dir.exists?("public/markdowns").should be_false
    page = follow_doc_setup(response, super_admin)
    page.body.should contain("The documentation repository URL is empty.")
    XML.parse_html(page.body).xpath_node("//input[@name='space:docs_repository_url']").not_nil!["value"].should eq("")
  end

  it "keeps invalid input on the form without saving or cloning" do
    super_admin = UserFactory.create &.email("docs-admin@example.com")

    response = ApiClient.new.post(
      "/admin/docs?backdoor_user_id=#{super_admin.id}&locale=en",
      space: {docs_repository_url: "ssh://example.com/docs.git"}
    )

    response.status_code.should eq(200)
    response.body.should contain("must be an http or https URL with a hostname")
    XML.parse_html(response.body).xpath_node("//input[@name='space:docs_repository_url']").not_nil!["value"].should eq("ssh://example.com/docs.git")
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should be_nil
    Dir.exists?("public/markdowns").should be_false
  end

  it "keeps the saved URL and existing files when cloning fails" do
    super_admin = UserFactory.create &.email("docs-admin@example.com")
    DocRepository.setup_spec_remote = setup_spec_remote
    Dir.mkdir("public/markdowns")
    File.write("public/markdowns/existing.md", "Keep this file\n")

    response = ApiClient.new.post(
      "/admin/docs?backdoor_user_id=#{super_admin.id}&locale=en",
      space: {docs_repository_url: "https://example.com/docs.git"}
    )

    response.status_code.should eq(302)
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should eq("https://example.com/docs.git")
    File.read("public/markdowns/existing.md").should eq("Keep this file\n")
    follow_doc_setup(response, super_admin).body.should contain("The repository URL was saved, but cloning failed:")
  end

  it "does not offer or repeat cloning for an existing incomplete repository" do
    super_admin = UserFactory.create &.email("docs-admin@example.com")
    repository = Agate::Repository.init(MarkdownFile::ROOT) { |options| options.mkpath = true }
    repository.close

    page = ApiClient.new.get("/docs/index?backdoor_user_id=#{super_admin.id}&locale=en")
    page.body.should contain("A repository already exists")
    XML.parse_html(page.body).xpath_node("//form[@action='/admin/docs']").should be_nil
    XML.parse_html(page.body).xpath_node("//form[@action='/admin/docs/sync']").should_not be_nil

    response = ApiClient.new.post(
      "/admin/docs?backdoor_user_id=#{super_admin.id}&locale=en",
      space: {docs_repository_url: "https://example.com/another.git"}
    )

    response.status_code.should eq(302)
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should be_nil
    follow_doc_setup(response, super_admin).body.should contain("It was not cloned again")
  end

  it "lets administrators sync a repaired remote from setup and uses the same form on normal documents" do
    admin = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create
    DocRepository.clone(url: setup_spec_remote(include_home: false))
    original_hash = DocRepository.version.not_nil!.commit_hash

    {nil, member.id, admin.id}.each do |id|
      path = "/docs/index?locale=en"
      path += "&backdoor_user_id=#{id}" if id
      page = ApiClient.new.get(path)
      form = XML.parse_html(page.body).xpath_node("//form[@action='/admin/docs/sync']")
      form.nil?.should eq(id != admin.id)
      version = XML.parse_html(page.body).xpath_node("//*[@data-doc-repository-version]").not_nil!
      version.xpath_node(".//code").not_nil!["title"].should eq(original_hash)
      version.content.should contain(original_hash[0, 10])
      if form
        form["hx-boost"].should eq("true")
        form["hx-disable"].should eq("find button[type=submit]")
        form.xpath_node(".//button[@type='submit']/span[@role='status']").not_nil!.content.should eq("Syncing...")
      end
    end

    Agate::Repository.open("remote") do |repository|
      File.write("remote/index.md", "# Repaired document\n")
      index = repository.index
      index.add("index.md")
      index.write
      tree = Agate::Tree.lookup(repository, index.write_tree)
      author = Agate::Signature.create("Docs Test", "docs@example.com", Time.utc)
      Agate::Commit.create(repository, "Add missing home page", tree, author, author, [repository.last_commit])
      repository.tags.create_lightweight("v2", repository.last_commit)
    end

    response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")

    response.status_code.should eq(302)
    File.read("public/markdowns/index.md").should eq("# Repaired document\n")
    page = follow_doc_setup(response, admin)
    page.body.should contain("Documentation synced.")
    page.body.should contain("Repaired document")
    document = XML.parse_html(page.body)
    sync_form = document.xpath_node("//form[@action='/admin/docs/sync']").not_nil!
    sync_form["hx-boost"].should eq("true")
    sync_form["hx-disable"].should eq("find button[type=submit]")
    sync_form.xpath_node(".//button[@type='submit']/span[@role='status']").not_nil!.content.should eq("Syncing...")
    version = document.xpath_node("//*[@data-doc-repository-version]").not_nil!
    version.content.should contain("v2")
    version.xpath_node(".//code").not_nil!["title"].should eq(DocRepository.version.not_nil!.commit_hash)
    version.xpath_node(".//code").not_nil!["title"].should_not eq(original_hash)
    document.xpath_node("//form[@action='/admin/docs']").should be_nil

    {nil, member.id}.each do |id|
      path = "/docs/index?locale=en"
      path += "&backdoor_user_id=#{id}" if id
      document = XML.parse_html(ApiClient.new.get(path).body)
      version = document.xpath_node("//*[@data-doc-repository-version]").not_nil!
      version.content.should contain("v2")
      version.xpath_node(".//code").not_nil!["title"].should eq(DocRepository.version.not_nil!.commit_hash)
      document.xpath_node("//form[@action='/admin/docs/sync']").should be_nil
    end
  end

  it "keeps sync available when required files are still missing or fetching fails" do
    admin = UserFactory.create &.role(User::Role::Admin)
    DocRepository.clone(url: setup_spec_remote(include_home: false))

    response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")
    page = follow_doc_setup(response, admin)
    page.body.should contain("The repository was synced, but navigation.yml or index.md is still missing.")
    XML.parse_html(page.body).xpath_node("//form[@action='/admin/docs/sync']").should_not be_nil

    File.rename("remote", "unavailable-remote")
    response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")
    page = follow_doc_setup(response, admin)
    page.body.should contain("Could not sync documentation:")
    XML.parse_html(page.body).xpath_node("//form[@action='/admin/docs/sync']").should_not be_nil
    File.read("public/markdowns/navigation.yml").should contain("Cloned docs")
  end

  it "requires administrator access for sync and reports a repository that has not been cloned" do
    member = UserFactory.create
    ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{member.id}").status_code.should eq(404)
    ApiClient.new.post("/admin/docs/sync").headers["Location"].should contain("/sign_in")

    admin = UserFactory.create &.role(User::Role::Admin)
    response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")
    follow_doc_setup(response, admin).body.should contain("No documentation repository exists. Clone it first.")
    Dir.exists?("public/markdowns").should be_false
  end

  it "translates the reason for a missing upstream into the selected language" do
    admin = UserFactory.create &.role(User::Role::Admin)
    DocRepository.clone(url: setup_spec_remote(include_home: false))
    Agate::Repository.open(MarkdownFile::ROOT) do |repository|
      repository.branches["documentation"].upstream = nil
    end

    {
      "en"    => "Could not sync documentation: The current branch has no upstream",
      "zh-CN" => "同步文档失败：当前分支未配置上游分支",
    }.each do |locale, message|
      response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=#{locale}")

      page = follow_doc_setup(response, admin, locale)
      page.body.should contain(message)
      page.body.should_not contain("The current branch has no upstream") if locale == "zh-CN"
    end
  end

  it "rejects ordinary users and administrators without changing settings or files" do
    {UserFactory.create, UserFactory.create(&.role(User::Role::Admin))}.each do |user|
      response = ApiClient.new.post(
        "/admin/docs?backdoor_user_id=#{user.id}",
        space: {docs_repository_url: "https://example.com/docs.git"}
      )

      response.status_code.should eq(404)
    end

    guest = ApiClient.new.post("/admin/docs", space: {docs_repository_url: "https://example.com/docs.git"})
    guest.headers["Location"].should contain("/sign_in")
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should be_nil
    Dir.exists?("public/markdowns").should be_false
  end
end
