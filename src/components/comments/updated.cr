# 编辑成功的响应：替换评论正文并高亮卡片，同时更新页面右上角的成功提示。
class Comments::Updated < BaseComponent
  needs formatter : Tartrazine::Formatter
  needs comment : Comment
  needs flash : Lucky::FlashStore

  def render : Nil
    mount(
      Comments::CardContent,
      formatter: formatter,
      comment: comment,
      highlight: true
    )

    tag("hx-partial", hx_target: "#page-flash", hx_swap: "innerHTML show:none") do
      mount Shared::FlashMessages, flash: flash
    end
  end
end
