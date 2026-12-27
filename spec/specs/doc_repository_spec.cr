require "../spec_helper"
require "file_utils"

private def with_doc_repository_workspace(&)
  directory = File.tempname("doc-repository")
  Dir.mkdir(directory)

  begin
    Dir.cd(directory) do
      Dir.mkdir("public")
      yield
    end
  ensure
    FileUtils.rm_r(directory)
  end
end

private def create_doc_remote(branch : String) : String
  directory = File.join(Dir.current, "remote")
  repository = Agate::Repository.init(directory) do |options|
    options.mkpath = true
    options.initial_head = branch
  end

  begin
    File.write(File.join(directory, "navigation.yml"), "- path: /docs/index\n  title: Docs\n")
    File.write(File.join(directory, "index.md"), "# Initial docs\n")
    index = repository.index
    index.add("navigation.yml")
    index.add("index.md")
    index.write
    tree = Agate::Tree.lookup(repository, index.write_tree)
    author = Agate::Signature.create("Docs Test", "docs@example.com", Time.utc)
    initial_id = Agate::Commit.create(repository, "Initial docs", tree, author, author)

    File.write(File.join(directory, "index.md"), "# #{branch} docs\n")
    index.add("index.md")
    index.write
    tree = Agate::Tree.lookup(repository, index.write_tree)
    parent = Agate::Commit.lookup(repository, initial_id)
    Agate::Commit.create(repository, "Update docs", tree, author, author, [parent])
  ensure
    repository.close
  end

  "file://#{directory}"
end

private def commit_doc_file(directory : String, content : String) : Agate::OID
  Agate::Repository.open(directory) do |repository|
    File.write(File.join(directory, "index.md"), content)
    index = repository.index
    index.add("index.md")
    index.write
    tree = Agate::Tree.lookup(repository, index.write_tree)
    author = Agate::Signature.create("Docs Test", "docs@example.com", Time.utc)
    Agate::Commit.create(repository, "Update document", tree, author, author, [repository.last_commit])
  end
end

describe GitRepository do
  it "has no version before a repository has a commit" do
    with_doc_repository_workspace do
      DocRepository.version.should be_nil
      repository = Agate::Repository.init(MarkdownFile::ROOT) { |options| options.mkpath = true }
      repository.close

      DocRepository.version.should be_nil
    end
  end

  it "reads the current commit and exact lightweight and annotated tags from the repository each time" do
    with_doc_repository_workspace do
      DocRepository.clone(url: create_doc_remote("main"))
      original_hash = Agate::Repository.open(MarkdownFile::ROOT) do |repository|
        commit = repository.last_commit
        tagger = Agate::Signature.create("Docs Test", "docs@example.com", Time.utc)
        repository.tags.create_lightweight("v1", commit)
        repository.tags.create("release", commit, tagger, "Documentation release")
        repository.tags.create_lightweight("old", commit.parents.first)
        commit.oid.to_s
      end

      version = DocRepository.version.not_nil!
      version.commit_hash.should eq(original_hash)
      version.tags.should eq(["release", "v1"])

      updated_id = commit_doc_file("public/markdowns", "# New local commit\n")
      version = DocRepository.version.not_nil!
      version.commit_hash.should eq(updated_id.to_s)
      version.tags.should be_empty
    end
  end

  it "clones and pulls at the supplied path without depending on the documentation directory" do
    with_doc_repository_workspace do
      url = create_doc_remote("main")
      path = Path[Dir.current, "checkout"]
      GitRepository.clone(url: url, path: path)
      File.read(path / "index.md").should eq("# main docs\n")
      target = commit_doc_file("remote", "# Updated checkout\n")

      GitRepository.pull(path: path)

      File.read(path / "index.md").should eq("# Updated checkout\n")
      Agate::Repository.open(path) do |repository|
        repository.head.target_id.should eq(target)
      end
      GitRepository.version(path: path).not_nil!.commit_hash.should eq(target.to_s)
      Dir.exists?(MarkdownFile::ROOT).should be_false
    end
  end
end

describe DocRepository do
  it "builds GitHub edit links from the configured repository, checked-out branch and relative file path" do
    {"documentation" => "documentation", "feature/docs" => "feature%2Fdocs"}.each do |branch, encoded_branch|
      with_doc_repository_workspace do
        DocRepository.clone(url: create_doc_remote(branch))

        {"https://github.com/example/notes", "https://github.com/example/notes.git/"}.each do |url|
          DocRepository.edit_url(url: url, markdown_path: "public/markdowns/install/guide.md").should eq(
            "https://github.com/example/notes/edit/#{encoded_branch}/install/guide.md"
          )
          DocRepository.edit_url(url: url, markdown_path: "public/markdowns/安装/开始 使用.md").should eq(
            "https://github.com/example/notes/edit/#{encoded_branch}/#{URI.encode_path("安装/开始 使用.md")}"
          )
        end

        DocRepository.edit_url(url: "", markdown_path: "public/markdowns/index.md").should be_nil
        DocRepository.edit_url(url: "https://gitlab.com/example/notes.git", markdown_path: "public/markdowns/index.md").should be_nil
      end
    end
  end

  it "does not guess an edit branch for files without a repository or a detached checkout" do
    with_doc_repository_workspace do
      url = "https://github.com/example/notes.git"
      DocRepository.edit_url(url: url, markdown_path: "public/markdowns/index.md").should be_nil

      DocRepository.clone(url: create_doc_remote("main"))
      Agate::Repository.open(MarkdownFile::ROOT) do |repository|
        repository.tags.create_lightweight("detached", repository.last_commit)
        repository.head = "refs/tags/detached"
        repository.head_detached?.should be_true
      end
      DocRepository.edit_url(url: url, markdown_path: "public/markdowns/index.md").should be_nil
    end
  end

  it "clones the remote default branch with its files, Git directory and history" do
    {"main", "master", "documentation"}.each do |branch|
      with_doc_repository_workspace do
        url = create_doc_remote(branch)

        DocRepository.clone(url: url)

        File.read("public/markdowns/index.md").should eq("# #{branch} docs\n")
        File.read("public/markdowns/navigation.yml").should contain("/docs/index")
        Dir.exists?("public/markdowns/.git").should be_true

        Agate::Repository.open(MarkdownFile::ROOT) do |repository|
          repository.bare?.should be_false
          repository.head.name.should eq("refs/heads/#{branch}")
          repository.remotes["origin"].url.should eq(url)
          repository.last_commit.message.should eq("Update docs")
          repository.last_commit.parents.first.message.should eq("Initial docs")
        end
      end
    end
  end

  it "does not overwrite a nonempty document directory or an existing repository" do
    {false, true}.each do |existing_repository|
      with_doc_repository_workspace do
        url = create_doc_remote("main")
        if existing_repository
          DocRepository.clone(url: url)
        else
          Dir.mkdir("public/markdowns")
        end
        File.write("public/markdowns/index.md", "Keep existing content\n")

        expect_raises(Agate::Error) do
          DocRepository.clone(url: url)
        end

        File.read("public/markdowns/index.md").should eq("Keep existing content\n")
        Agate.repository?(MarkdownFile::ROOT).should eq(existing_repository)
      end
    end
  end

  it "reports clone failures without creating a usable repository" do
    with_doc_repository_workspace do
      expect_raises(Agate::Error) do
        DocRepository.clone(url: "file://#{Dir.current}/missing-repository")
      end

      Agate.repository?(MarkdownFile::ROOT).should be_false
    end
  end

  it "syncs the cloned branch and does not create a merge commit on repeated syncs" do
    {"main", "master", "documentation"}.each do |branch|
      with_doc_repository_workspace do
        DocRepository.clone(url: create_doc_remote(branch))
        target = commit_doc_file("remote", "# Updated remotely\n")

        2.times do
          DocRepository.sync

          File.read("public/markdowns/index.md").should eq("# Updated remotely\n")
          Agate::Repository.open(MarkdownFile::ROOT) do |repository|
            repository.head.name.should eq("refs/heads/#{branch}")
            repository.head.target_id.should eq(target)
            repository.last_commit.parents.size.should eq(1)
          end
        end
      end
    end
  end

  it "discards tracked local edits and divergent commits to match the upstream" do
    {false, true}.each do |local_commit|
      with_doc_repository_workspace do
        DocRepository.clone(url: create_doc_remote("main"))
        if local_commit
          commit_doc_file("public/markdowns", "# Local content\n")
        else
          File.write("public/markdowns/index.md", "# Local content\n")
        end
        target = commit_doc_file("remote", "# Remote content\n")

        DocRepository.sync

        File.read("public/markdowns/index.md").should eq("# Remote content\n")
        Agate::Repository.open(MarkdownFile::ROOT) do |repository|
          repository.head.target_id.should eq(target)
        end
      end
    end
  end

  it "restores tracked edits and deletions even when the upstream has not changed, without removing untracked files" do
    with_doc_repository_workspace do
      DocRepository.clone(url: create_doc_remote("main"))
      File.write("public/markdowns/index.md", "# Local edit\n")
      File.delete("public/markdowns/navigation.yml")
      File.write("public/markdowns/untracked.md", "Keep untracked content\n")

      DocRepository.sync

      File.read("public/markdowns/index.md").should eq("# main docs\n")
      File.read("public/markdowns/navigation.yml").should contain("/docs/index")
      File.read("public/markdowns/untracked.md").should eq("Keep untracked content\n")
    end
  end

  it "follows rewritten upstream history instead of requiring a fast-forward" do
    with_doc_repository_workspace do
      DocRepository.clone(url: create_doc_remote("main"))
      target = Agate::Repository.open("remote") do |repository|
        previous_commit = repository.last_commit.parents.first
        repository.reset(previous_commit, :hard)
        previous_commit.oid
      end

      DocRepository.sync

      File.read("public/markdowns/index.md").should eq("# Initial docs\n")
      Agate::Repository.open(MarkdownFile::ROOT) do |repository|
        repository.head.target_id.should eq(target)
      end
    end
  end

  it "keeps the checkout unchanged when fetching fails" do
    with_doc_repository_workspace do
      DocRepository.clone(url: create_doc_remote("main"))
      original_head = Agate::Repository.open(MarkdownFile::ROOT) { |repository| repository.head.target_id }
      File.rename("remote", "unavailable-remote")

      expect_raises(Agate::Error) { DocRepository.sync }

      File.read("public/markdowns/index.md").should eq("# main docs\n")
      Agate::Repository.open(MarkdownFile::ROOT) do |repository|
        repository.head.target_id.should eq(original_head)
      end
    end
  end

  it "reports a missing upstream with a distinct error type" do
    with_doc_repository_workspace do
      DocRepository.clone(url: create_doc_remote("main"))
      Agate::Repository.open(MarkdownFile::ROOT) do |repository|
        repository.branches["main"].upstream = nil
      end

      {
        "en"    => "The current branch has no upstream",
        "zh-CN" => "当前分支未配置上游分支",
      }.each do |locale, message|
        Rosetta.with_locale(locale) do
          expect_raises(GitRepository::MissingUpstreamError, message) { DocRepository.sync }
        end
      end
    end
  end
end
