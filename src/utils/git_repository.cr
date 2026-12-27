require "agate"
require "rosetta"

module GitRepository
  include Rosetta::Translatable

  record Version, commit_hash : String, tags : Array(String)

  class MissingUpstreamError < Agate::Error
  end

  class MissingRemoteError < Agate::Error
  end

  class NonFastForwardError < Agate::Error
  end

  # 跟随远端默认分支，保留完整仓库和工作区。
  def self.clone(*, url : String, path : String | Path) : Nil
    Agate::Repository.clone_at(url, path).close
  end

  # 相当于 git pull --ff-only，不创建合并提交。
  def self.pull(*, path : String | Path) : Nil
    Agate::Repository.open(path) do |repository|
      head = repository.head
      branch = repository.branches[head.shorthand]
      upstream = branch.upstream || raise MissingUpstreamError.new(r(".missing_upstream").t)
      remote = upstream.remote || raise MissingRemoteError.new(r(".missing_remote").t)
      remote.fetch
      target = branch.upstream.not_nil!.peel

      unless repository.merge_base?(head.target_id, target.oid) == head.target_id
        raise NonFastForwardError.new(r(".non_fast_forward").t)
      end

      repository.checkout_tree(target)
      head.update(target.oid, "Pull (fast-forward)")
    end
  end

  def self.version(*, path : String | Path) : Version?
    return unless Agate.repository?(path)

    Agate::Repository.open(path) do |repository|
      return if repository.head_unborn?

      commit_id = repository.head.target_id
      tags = repository.tags.select do |name|
        repository.references["refs/tags/#{name}"].peel.oid == commit_id
      end

      Version.new(commit_id.to_s, tags.sort)
    end
  end

  def self.current_branch(*, path : String | Path) : String?
    return unless Agate.repository?(path)

    Agate::Repository.open(path) do |repository|
      return if repository.head_unborn? || repository.head_detached?

      repository.head.shorthand
    end
  end
end
