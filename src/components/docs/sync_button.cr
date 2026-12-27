class Docs::SyncButton < BaseComponent
  def render : Nil
    return unless current_user.try(&.admin?) && DocRepository.exists?

    form_for Admin::Docs::Sync, hx_boost: "false" do
      submit(
        r(".label").t,
        class: "action-button action-button-neutral cursor-pointer"
      )
    end
  end
end
