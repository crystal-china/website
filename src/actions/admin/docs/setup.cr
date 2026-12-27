class Admin::Docs::Setup < SuperAdminAction
  post "/admin/docs" do
    if DocRepository.exists?
      flash.failure = r(".already_cloned").t
      return redirect to: ::Docs::Markdowns.with(requested_path: "index")
    end

    space = context.site_space.not_nil!
    url = params.nested?("space")["docs_repository_url"]? || space.docs_repository_url || Space::DEFAULT_DOCS_REPOSITORY_URL

    # 只保存仓库地址，不接受表单中夹带的其他站点设置。
    UpdateSpaceSettings.update(space, docs_repository_url: url) do |operation, _|
      if operation.saved?
        url = operation.docs_repository_url.value.to_s

        if url.blank?
          flash.failure = r(".repository_required").t
        else
          DocRepository.clone(url: url)
          if DocSetup.missing_files.empty?
            DocContent.sync_all
            flash.success = r(".cloned").t
          else
            flash.failure = r(".incomplete_repository").t
          end
        end

        redirect to: ::Docs::Markdowns.with(requested_path: "index")
      else
        # 地址不合法
        context.response.headers["HX-Push-Url"] = "false"
        html(
          ::Docs::SetupPage,
          missing_files: DocSetup.missing_files,
          repository_exists: DocRepository.exists?,
          operation: operation
        )
      end
    end
  rescue error : Agate::Error | File::Error | DocContent::IncompleteDirectoryError | PQ::PQError | YAML::ParseException
    # 克隆或内容同步失败
    flash.failure = r(".clone_failed").t(message: error.message.to_s)

    redirect to: ::Docs::Markdowns.with(requested_path: "index")
  end
end
