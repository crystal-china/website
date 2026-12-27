class Docs::RepositoryVersion < BaseComponent
  def render : Nil
    return unless version = DocRepository.version

    para class: "not-prose my-2 break-all text-xs text-gray-600", data_doc_repository_version: "" do
      text "#{r(".label").t} "
      text "#{version.tags.join(", ")} / " unless version.tags.empty?
      code version.commit_hash[0, 10], title: version.commit_hash
    end
  end
end
