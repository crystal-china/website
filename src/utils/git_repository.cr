require "agate"

module GitRepository
  # 跟随远端默认分支，保留完整仓库和工作区。
  def self.clone(*, url : String, path : String | Path) : Nil
    Agate::Repository.clone_at(url, path).close
  end

  # 相当于 git pull --ff-only，不创建合并提交。
  def self.pull(*, path : String | Path) : Nil
    Agate::Repository.open(path) do |repository|
      head = repository.head
      branch = repository.branches[head.shorthand]
      upstream = branch.upstream || raise Agate::Error.new("The current branch has no upstream")
      remote = upstream.remote || raise Agate::Error.new("The current branch has no remote")
      remote.fetch
      target = branch.upstream.not_nil!.peel

      unless repository.merge_base?(head.target_id, target.oid) == head.target_id
        raise Agate::Error.new("The current branch cannot be fast-forwarded")
      end

      repository.checkout_tree(target)
      head.update(target.oid, "Pull (fast-forward)")
    end
  end
end
