class Admin::Users::Updated < BaseComponent
  needs user : User
  needs flash : Lucky::FlashStore

  def render : Nil
    mount Admin::Users::Row, user: user

    tag("hx-partial", hx_target: "#page-flash", hx_swap: "innerHTML show:none") do
      mount Shared::FlashMessages, flash: flash
    end
  end
end
