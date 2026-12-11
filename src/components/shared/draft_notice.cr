class Shared::DraftNotice < BaseComponent
  def render : Nil
    div(
      data_draft_notice: "",
      hidden: true,
      class: "py-2 text-center text-xs text-gray-600"
    ) do
      span r(".restored").t
      text " "
      button r(".discard").t, type: "button", data_discard_draft: "", class: "cursor-pointer border-0 bg-transparent p-0 text-[#145591] hover:underline"
    end
  end
end
