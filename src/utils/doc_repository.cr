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
end
