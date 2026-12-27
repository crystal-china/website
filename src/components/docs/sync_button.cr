class Docs::SyncButton < BaseComponent
  def render : Nil
    return unless current_user.try(&.admin?) && DocRepository.exists?

    form_for(
      Admin::Docs::Sync,
      class: "group",
      hx_boost: "true",
      hx_disable: "find button[type=submit]"
    ) do
      button(
        type: "submit",
        class: "action-button action-button-neutral cursor-pointer disabled:cursor-wait disabled:opacity-60"
      ) do
        span r(".label").t, class: "group-[.htmx-request]:hidden"
        span r(".syncing").t, class: "hidden group-[.htmx-request]:inline", role: "status"
      end
    end
  end
end
