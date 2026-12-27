class Docs::SetupPage < MainLayout
  needs missing_files : Array(String)
  needs repository_exists : Bool
  needs operation : UpdateSpaceSettings

  def page_title : String
    r(".page_title").t
  end

  def content : Nil
    section class: "#{page_container_classes} page-content" do
      article class: "prose-neutral mx-auto max-w-3xl prose" do
        h1 r(".heading").t
        para r(".introduction").t
        para do
          guide_url = DocSetup.guide_url(filename: r(".repository_guide_filename").t)

          a(
            r(".repository_guide").t,
            href: guide_url,
            target: "_blank",
            rel: "noopener"
          )
        end

        render_missing_files

        if repository_exists?
          para r(".repository_exists").t
          mount Docs::SyncButton
          mount Docs::RepositoryVersion
        elsif current_user.try(&.super_admin?)
          render_clone_form
        else
          render_sign_in_help
        end
      end
    end
  end

  private def render_missing_files : Nil
    unless missing_files.empty?
      h2 r(".missing_files").t
      ul do
        missing_files.each do |path|
          li do
            code path
          end
        end
      end
    end
  end

  private def render_clone_form : Nil
    form_for(
      Admin::Docs::Setup,
      class: "group not-prose space-y-4",
      hx_disable: "find button[type=submit]"
    ) do
      mount(
        Shared::Field,
        attribute: operation.docs_repository_url,
        label_text: r("fields.docs_repository_url").t,
        &.url_input(value: operation.docs_repository_url.value || Space::DEFAULT_DOCS_REPOSITORY_URL)
      )
      para r(".repository_help").t, class: "text-sm text-gray-600"
      button type: "submit", class: "form-submit disabled:cursor-wait disabled:opacity-60" do
        span r(".clone").t, class: "group-[.htmx-request]:hidden"
        span r(".cloning").t, class: "hidden group-[.htmx-request]:inline", role: "status"
      end
    end
  end

  private def render_sign_in_help : Nil
    para r(".admin_help").t

    unless current_user
      link(
        r("common.sign_in").t,
        to: SignIns::New.with(return_to: current_path),
        class: "form-submit"
      )
    end
  end
end
