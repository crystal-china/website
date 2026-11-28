class Shared::UserName < BaseComponent
  needs user : User
  # 点击姓名可进入用户的个人主页；false 时仅显示文字。
  needs linked : Bool = true
  # 昵称和 @账号上下排列；false 时横向排列。
  needs stacked : Bool = false
  # 在昵称旁显示 @账号；false 时只显示昵称。
  needs show_login_name : Bool = true

  def render : Nil
    classes = stacked? ? "user-name user-name-stacked" : "user-name"

    if linked? && !user.soft_deleted?
      link(to: Users::Show.with(login_name: user.login_name), class: classes) do
        render_names
      end
    else
      span(class: classes) do
        render_names
      end
    end
  end

  private def render_names : Nil
    span user.nickname, class: "user-name-nickname"

    if user.soft_deleted?
      span r("common.deleted_user").t, class: "ml-1 text-xs text-gray-500"
    end

    if show_login_name?
      text " "
      span "@#{user.login_name}", class: "user-name-login"
    end
  end
end
