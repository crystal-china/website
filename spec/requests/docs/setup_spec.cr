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

private def commit_setup_spec_remote(*, files : Hash(String, String), deleted_files : Array(String) = [] of String) : Nil
  Agate::Repository.open("remote") do |repository|
    index = repository.index
    files.each do |path, content|
      target = Path["remote", path]
      Dir.mkdir_p(target.parent)
      File.write(target, content)
      index.add(path)
    end
    deleted_files.each do |path|
      File.delete(Path["remote", path])
      index.remove(path)
    end
    index.write
    tree = Agate::Tree.lookup(repository, index.write_tree)
    author = Agate::Signature.create("Docs Test", "docs@example.com", Time.utc)
    Agate::Commit.create(repository, "Update documentation", tree, author, author, [repository.last_commit])
  end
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
    commit_setup_spec_remote(files: {
      "unvisited.md" => "# CloneSearchNeedle\n",
    })

    response = ApiClient.new.post(
      "/admin/docs?backdoor_user_id=#{super_admin.id}&locale=en",
      space: {docs_repository_url: " https://example.com/docs.git ", name: "must-not-change"}
    )

    response.status_code.should eq(303)
    space = Space::BaseQuery.find(Space::DEFAULT_ID)
    space.docs_repository_url.should eq("https://example.com/docs.git")
    space.name.should eq("Crystal 中文社区")
    File.read("public/markdowns/index.md").should eq("# Cloned document\n")
    unvisited = DocQuery.new.path_index("/docs/unvisited").first
    unvisited.view_count.should eq(0)
    CommentSectionQuery.new.doc_id(unvisited.id).first.source_title.should eq("/docs/unvisited")
    search = ApiClient.new.get("/htmx/search?scope=docs&q=CloneSearchNeedle&backdoor_user_id=#{super_admin.id}")
    search.status_code.should eq(200)
    search.body.should contain(%(href="/docs/unvisited"))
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

    response.status_code.should eq(303)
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

    response.status_code.should eq(303)
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should eq("https://example.com/docs.git")
    File.read("public/markdowns/existing.md").should eq("Keep this file\n")
    follow_doc_setup(response, super_admin).body.should contain("The repository URL was saved, but cloning or document indexing failed:")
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

    response.status_code.should eq(303)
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

    response.status_code.should eq(303)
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

  it "indexes unvisited documents and updates comment source titles when only navigation changes" do
    admin = UserFactory.create &.role(User::Role::Admin)
    url = setup_spec_remote
    commit_setup_spec_remote(files: {
      "navigation.yml" => "- path: /docs/index\n  title: Home\n- path: /docs/existing\n  title: Original source title\n",
      "existing.md"    => "# Existing document body\n",
    })
    DocRepository.clone(url: url)
    ApiClient.new.get("/docs/existing?locale=en").status_code.should eq(200)
    doc = DocQuery.new.path_index("/docs/existing").first
    section = CommentSectionQuery.new.doc_id(doc.id).first
    comment = CreateComment.create!(user_id: admin.id, comment_section_id: section.id, content: "SourceTitleSearchNeedle")
    commit_setup_spec_remote(files: {
      "navigation.yml" => "- path: /docs/index\n  title: Home\n- path: /docs/existing\n  title: Updated source title\n- path: /docs/unvisited\n  title: Unvisited chapter\n",
      "unvisited.md"   => "# SyncSearchNeedle\n",
    })

    response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")

    response.status_code.should eq(303)
    unvisited = DocQuery.new.path_index("/docs/unvisited").first
    unvisited.view_count.should eq(0)
    unvisited.content.should eq("# SyncSearchNeedle\n")
    CommentSectionQuery.new.doc_id(unvisited.id).first.source_title.should eq("Unvisited chapter")
    doc.reload.content_updated_at.should eq(doc.content_updated_at)
    doc.reload.updated_at.should eq(doc.updated_at)
    section.reload.source_title.should eq("Updated source title")
    section.reload.updated_at.should eq(section.updated_at)

    search = ApiClient.new.get("/htmx/search?scope=docs&q=SyncSearchNeedle&backdoor_user_id=#{admin.id}")
    search.status_code.should eq(200)
    search.body.should contain(%(href="/docs/unvisited"))
    search = ApiClient.new.get("/htmx/search?scope=docs&q=SourceTitleSearchNeedle&backdoor_user_id=#{admin.id}")
    search.status_code.should eq(200)
    search.body.should contain(%(href="/comments/#{comment.id}"))
    search.body.should contain("Updated source title")
    search.body.should_not contain("Original source title")
  end

  it "does not mark existing documents missing when navigation or Markdown files are absent" do
    doc = SaveDoc.create!(path_index: "/docs/keep", content: "Keep existing content")
    section = CommentSectionQuery.new.doc_id(doc.id).first
    Dir.mkdir("public/markdowns")
    File.write("public/markdowns/index.md", "# Incomplete repository\n")

    expect_raises(DocContent::IncompleteDirectoryError) { DocContent.sync_all }
    doc.reload.content.should eq("Keep existing content")
    section.reload.target_available?.should be_true

    File.delete("public/markdowns/index.md")
    File.write(DocNavigation::CONFIG_PATH, "[]\n")
    expect_raises(DocContent::IncompleteDirectoryError) { DocContent.sync_all }
    doc.reload.content.should eq("Keep existing content")
    section.reload.target_available?.should be_true
  end

  it "links to the configured GitHub repository and actual branch on full and partial document pages" do
    url = setup_spec_remote
    commit_setup_spec_remote(files: {"install/guide.md" => "# Installation guide\n"})
    DocRepository.clone(url: url)
    space = Space::BaseQuery.find(Space::DEFAULT_ID)

    {
      nil                                     => "https://github.com/crystal-china/docs",
      "https://github.com/example/notes.git/" => "https://github.com/example/notes",
    }.each do |repository_url, web_url|
      UpdateSpaceSettings.update!(space, docs_repository_url: repository_url)
      {"en" => "Edit this page on GitHub", "zh-CN" => "在 GitHub 编辑此页"}.each do |locale, label|
        {"full", "partial"}.each do |request_type|
          page = ApiClient.new.headers("HX-Request-Type": request_type).get("/docs/install/guide?locale=#{locale}")
          document = XML.parse_html(page.body)
          expected_url = "#{web_url}/edit/documentation/install/guide.md"

          page.status_code.should eq(200)
          document.xpath_node("//a[@href='#{expected_url}']").not_nil!.content.should eq(label)
          document.xpath_node("//a[contains(@href, '/public/markdowns/')]").should be_nil
        end
      end
    end

    UpdateSpaceSettings.update!(space, docs_repository_url: "")
    page = ApiClient.new.get("/docs/install/guide?locale=en")
    XML.parse_html(page.body).xpath_node("//a[contains(@href, '/edit/')]").should be_nil
  end

  it "reuses parsed navigation when only the modification time changes" do
    Dir.mkdir("public/markdowns")
    File.write(DocNavigation::CONFIG_PATH, "- path: /docs/index\n  title: Unchanged\n")
    DocNavigation.load
    navigation = DocNavigation.navigation
    pages = DocNavigation.pages
    pages_by_path = DocNavigation.pages_by_path
    changed_time = File.info(DocNavigation::CONFIG_PATH).modification_time + 1.minute
    File.utime(changed_time, changed_time, DocNavigation::CONFIG_PATH)

    DocNavigation.load

    DocNavigation.navigation.should be(navigation)
    DocNavigation.pages.should be(pages)
    DocNavigation.pages_by_path.should be(pages_by_path)
  end

  it "refreshes all navigation caches when file content changes but the modification time does not" do
    Dir.mkdir("public/markdowns")
    File.write(DocNavigation::CONFIG_PATH, "- path: /docs/index\n  title: Before\n")
    DocNavigation.load
    modified_at = File.info(DocNavigation::CONFIG_PATH).modification_time
    File.write(DocNavigation::CONFIG_PATH, "- path: /docs/index\n  title: After\n- path: /docs/added\n  title: Added\n")
    File.utime(modified_at, modified_at, DocNavigation::CONFIG_PATH)

    DocNavigation.load

    DocNavigation.navigation.map(&.title).should eq(["After", "Added"])
    DocNavigation.pages.map(&.path).should eq(["/docs/index", "/docs/added"])
    DocNavigation.pages_by_path["/docs/index"].title.should eq("After")
    DocNavigation.pages_by_path["/docs/added"].title.should eq("Added")
  end

  it "refreshes navigation and content after sync for full and partial responses" do
    admin = UserFactory.create &.role(User::Role::Admin)
    DocRepository.clone(url: setup_spec_remote)
    ApiClient.new.get("/docs/index?locale=en").status_code.should eq(200)
    previous_body = "Cloned document"
    previous_digest = DocQuery.new.path_index("/docs/index").first.content_digest

    {"full", "partial"}.each do |request_type|
      DocNavigation.load
      previous_title = DocNavigation.pages_by_path["/docs/index"].title
      title = "#{request_type} updated title"
      body = "#{request_type} updated document body"
      commit_setup_spec_remote(files: {
        "navigation.yml" => "- path: /docs/index\n  title: #{title}\n  sub_title: Updated subtitle\n",
        "index.md"       => "# #{body}\n",
      })

      response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")
      response.status_code.should eq(303)
      response.headers["Location"].should eq("/docs/index")
      page = ApiClient.new.headers("HX-Request-Type": request_type).get("/docs/index?locale=en")
      document = XML.parse_html(page.body)

      page.status_code.should eq(200)
      page.body.includes?("<!DOCTYPE").should eq(request_type == "full")
      document.xpath_node("//h1[@class='doc-page-title']").not_nil!.content.should eq(title)
      document.xpath_node("//p[@class='doc-page-subtitle']").not_nil!.content.should eq("Updated subtitle")
      document.xpath_node("//*[@id='sidebar']//a[@href='/docs/index']").not_nil!.content.should eq(title)
      document.xpath_node("//*[@id='doc-content']").not_nil!.content.should contain(body)
      page.body.should_not contain(previous_body)
      page.body.should_not contain(previous_title)
      DocNavigation.navigation.first.title.should eq(title)
      DocNavigation.pages.first.title.should eq(title)
      DocNavigation.pages_by_path["/docs/index"].title.should eq(title)
      doc = DocQuery.new.path_index("/docs/index").first
      doc.content.to_s.should contain(body)
      doc.content_digest.should_not eq(previous_digest)
      previous_body = body
      previous_digest = doc.content_digest
    end
  end

  it "adds and removes documents, nested navigation and pager links after sync without restarting Web" do
    admin = UserFactory.create &.role(User::Role::Admin)
    url = setup_spec_remote
    commit_setup_spec_remote(files: {
      "navigation.yml" => "- path: /docs/index\n  title: Home\n- path: /docs/chapter\n  title: Old chapter\n  children:\n    - path: /docs/removed\n      title: Removed page\n",
      "chapter.md"     => "# Original chapter body\n",
      "removed.md"     => "# Removed document body\n",
    })
    DocRepository.clone(url: url)
    ApiClient.new.get("/docs/chapter?locale=en").body.should contain("Original chapter body")
    ApiClient.new.get("/docs/removed?locale=en").status_code.should eq(200)
    DocNavigation.pages_by_path.has_key?("/docs/removed").should be_true

    commit_setup_spec_remote(
      files: {
        "navigation.yml"   => "- path: /docs/index\n  title: Home\n- path: /docs/chapter\n  title: Updated chapter\n  children:\n    - path: /docs/chapter/added\n      title: Added page\n",
        "chapter.md"       => "# Updated chapter body\n",
        "chapter/added.md" => "# Newly added document body\n",
      },
      deleted_files: ["removed.md"]
    )

    response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")
    response.status_code.should eq(303)
    home = XML.parse_html(follow_doc_setup(response, admin).body)
    home.xpath_node("//*[@id='sidebar']//a[@href='/docs/chapter/added']").not_nil!.content.should eq("Added page")
    home.xpath_node("//*[@id='sidebar']//a[@href='/docs/removed']").should be_nil
    DocNavigation.navigation[1].children.map(&.path).should eq(["/docs/chapter/added"])
    DocNavigation.pages.map(&.path).should eq(["/docs/index", "/docs/chapter", "/docs/chapter/added"])
    DocNavigation.pages_by_path.has_key?("/docs/removed").should be_false

    {"full", "partial"}.each do |request_type|
      client = ApiClient.new.headers("HX-Request-Type": request_type)
      chapter = client.get("/docs/chapter?locale=en")
      chapter.status_code.should eq(200)
      chapter.body.should contain("Updated chapter body")
      chapter.body.should_not contain("Original chapter body")
      document = XML.parse_html(chapter.body)
      document.xpath_node("//h1[@class='doc-page-title']").not_nil!.content.should eq("Updated chapter")
      document.xpath_node("//article/nav//a[@href='/docs/chapter/added']").should_not be_nil
      document.xpath_node("//article/nav//a[@href='/docs/removed']").should be_nil

      added = client.get("/docs/chapter/added?locale=en")
      added.status_code.should eq(200)
      added.body.should contain("Newly added document body")
      XML.parse_html(added.body).xpath_node("//h1[@class='doc-page-title']").not_nil!.content.should eq("Added page")
      client.get("/docs/removed?locale=en").status_code.should eq(404)
    end
    # An old database record must not make a removed Markdown file accessible.
    DocQuery.new.path_index("/docs/removed").any?.should be_true
  end

  it "keeps document identity, comments, reactions and counters when Git updates, removes and restores the same path" do
    VIEW_COUNT_CACHE.clear
    admin = UserFactory.create &.role(User::Role::Admin)
    reader = UserFactory.create
    url = setup_spec_remote
    navigation = "- path: /docs/index\n  title: Home\n- path: /docs/preserved\n  title: Preserved document\n"
    commit_setup_spec_remote(files: {
      "navigation.yml" => navigation,
      "preserved.md"   => "# Original document\n",
    })
    DocRepository.clone(url: url)
    ApiClient.new.get("/docs/preserved?locale=en").status_code.should eq(200)
    doc = DocQuery.new.path_index("/docs/preserved").first
    section = CommentSectionQuery.new.doc_id(doc.id).first
    root = CreateComment.create!(user_id: reader.id, comment_section_id: section.id, content: "Preserved root comment")
    reply = ReplyToComment.create!(user_id: admin.id, parent_id: root.id, content: "Preserved reply")
    ToggleReaction.run!(doc_id: doc.id, user_id: reader.id, reaction_type: "👍")
    ToggleReaction.run!(comment_id: root.id, user_id: admin.id, reaction_type: "❤️")
    SaveDoc.update!(doc, view_count: 17)
    original_doc = DocQuery.find(doc.id)
    original_section = CommentSectionQuery.find(section.id)
    original_root = CommentQuery.find(root.id)
    doc_reaction_ids = ReactionQuery.new.doc_id(doc.id).id.asc_order.map(&.id)
    comment_reaction_ids = ReactionQuery.new.comment_id(root.id).id.asc_order.map(&.id)

    {"updated", "deleted", "restored"}.each do |step|
      if step == "deleted"
        commit_setup_spec_remote(
          files: {"navigation.yml" => "- path: /docs/index\n  title: Home\n"},
          deleted_files: ["preserved.md"]
        )
      else
        commit_setup_spec_remote(files: {
          "navigation.yml" => navigation,
          "preserved.md"   => "# #{step} document\n",
        })
      end

      response = ApiClient.new.post("/admin/docs/sync?backdoor_user_id=#{admin.id}&locale=en")
      response.status_code.should eq(303)
      follow_doc_setup(response, admin).status_code.should eq(200)
      page = ApiClient.new.get("/docs/preserved?locale=en")
      page.status_code.should eq(step == "deleted" ? 404 : 200)
      page.body.should contain("#{step} document") unless step == "deleted"

      preserved_doc = DocQuery.new.path_index("/docs/preserved").first
      if step == "deleted"
        preserved_doc.content.should be_nil
      else
        preserved_doc.content.to_s.should contain("#{step} document")
      end
      preserved_doc.id.should eq(doc.id)
      DocQuery.new.path_index("/docs/preserved").select_count.should eq(1)
      preserved_doc.created_at.should eq(original_doc.created_at)
      preserved_doc.view_count.should eq(original_doc.view_count)
      preserved_doc.score.should eq(original_doc.score)
      preserved_doc.reaction_counts.to_json.should eq(original_doc.reaction_counts.to_json)
      preserved_section = CommentSectionQuery.new.doc_id(doc.id).first
      preserved_section.target_available?.should eq(step != "deleted")
      preserved_section.id.should eq(section.id)
      CommentSectionQuery.new.doc_id(doc.id).select_count.should eq(1)
      preserved_section.floor_counter.should eq(original_section.floor_counter)
      preserved_section.root_comments_count.should eq(original_section.root_comments_count)
      CommentQuery.new.comment_section_id(section.id).id.asc_order.map(&.id).should eq([root.id, reply.id])
      CommentQuery.find(root.id).content.should eq("Preserved root comment")
      CommentQuery.find(root.id).reaction_counts.to_json.should eq(original_root.reaction_counts.to_json)
      CommentQuery.find(root.id).descendants_count.should eq(original_root.descendants_count)
      CommentQuery.find(reply.id).parent_id.should eq(root.id)
      CommentQuery.find(reply.id).root_id.should eq(root.id)
      ReactionQuery.new.doc_id(doc.id).id.asc_order.map(&.id).should eq(doc_reaction_ids)
      ReactionQuery.new.comment_id(root.id).id.asc_order.map(&.id).should eq(comment_reaction_ids)

      search = ApiClient.new.get("/htmx/search?scope=docs&q=document&backdoor_user_id=#{admin.id}")
      if step == "deleted"
        search.body.should_not contain(%(href="/docs/preserved"))
      else
        search.body.should contain(%(href="/docs/preserved"))
      end
    end

    comments = ApiClient.new.get("/htmx/comments?comment_section_id=#{section.id}")
    comments.status_code.should eq(200)
    comments.body.should contain("Preserved root comment")
    replies = ApiClient.new.get("/htmx/comments?root_id=#{root.id}")
    replies.status_code.should eq(200)
    replies.body.should contain("Preserved reply")
  ensure
    VIEW_COUNT_CACHE.clear
  end

  it "shows the persisted version on first access without cloning, syncing or contacting the remote" do
    url = setup_spec_remote
    Agate::Repository.clone_at(url, MarkdownFile::ROOT).close
    commit_hash = Agate::Repository.open(MarkdownFile::ROOT) do |repository|
      repository.tags.create_lightweight("persisted-release", repository.last_commit)
      repository.head.target_id.to_s
    end
    File.rename("remote", "unavailable-remote")
    Space::BaseQuery.find(Space::DEFAULT_ID).docs_repository_url.should be_nil

    # Start with empty navigation caches, then return to the persisted checkout.
    Dir.mkdir_p("empty-web/public")
    Dir.cd("empty-web") { DocNavigation.load }
    DocNavigation.pages.should be_empty

    {"full", "partial"}.each do |request_type|
      page = ApiClient.new.headers("HX-Request-Type": request_type).get("/docs/index?locale=en")
      document = XML.parse_html(page.body)
      version = document.xpath_node("//*[@data-doc-repository-version]").not_nil!

      page.status_code.should eq(200)
      version.content.should contain("persisted-release")
      version.content.should contain(commit_hash[0, 10])
      version.xpath_node(".//code").not_nil!["title"].should eq(commit_hash)
      document.xpath_node("//*[@id='sidebar']//a[@href='/docs/index']").not_nil!.content.should eq("Cloned docs")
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
