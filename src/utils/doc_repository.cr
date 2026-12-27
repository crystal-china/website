module DocRepository
  # 跟随远端默认分支，保留完整仓库和工作区。
  def self.clone(*, url : String) : Nil
    Agate::Repository.clone_at(url, MarkdownFile::ROOT).close
  end
end
