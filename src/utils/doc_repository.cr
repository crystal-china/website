require "./git_repository"

module DocRepository
  def self.exists? : Bool
    Agate.repository?(MarkdownFile::ROOT)
  end

  def self.clone(*, url : String) : Nil
    GitRepository.clone(url: url, path: MarkdownFile::ROOT)
  end

  def self.sync : Nil
    GitRepository.pull(path: MarkdownFile::ROOT)
  end

  def self.version : GitRepository::Version?
    GitRepository.version(path: MarkdownFile::ROOT)
  end

  def self.edit_url(*, url : String, markdown_path : String) : String?
    return if url.blank?

    repository_url = URI.parse(url)
    return unless repository_url.host == "github.com"
    return unless branch = GitRepository.current_branch(path: MarkdownFile::ROOT)

    repository_path = repository_url.path.rstrip('/').chomp(".git")
    relative_path = Path[markdown_path].relative_to(MarkdownFile::ROOT).to_s
    "https://github.com#{repository_path}/edit/#{URI.encode_path_segment(branch)}/#{URI.encode_path(relative_path)}"
  end
end
