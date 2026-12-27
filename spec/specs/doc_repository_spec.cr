require "spec"
require "file_utils"
require "agate"
require "../../src/utils/markdown_file"
require "../../src/utils/doc_repository"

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

describe DocRepository do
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
end
