class Admin::Docs::Sync < AdminAction
  post "/admin/docs/sync" do
    if DocRepository.exists?
      DocRepository.sync

      if DocSetup.missing_files.empty?
        DocContent.sync_all
        flash.success = r(".synced").t
      else
        flash.failure = r(".incomplete_repository").t
      end
    else
      flash.failure = r(".repository_required").t
    end

    redirect to: ::Docs::Markdowns.with(requested_path: "index")
  rescue error : Agate::Error | File::Error | DocContent::IncompleteDirectoryError | PQ::PQError | YAML::ParseException
    flash.failure = r(".sync_failed").t(message: error.message.to_s)
    redirect to: ::Docs::Markdowns.with(requested_path: "index")
  end
end
