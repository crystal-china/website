class ContentHistory::Dialog < BaseComponent
  def render : Nil
    dialog(
      id: "content-history-dialog",
      class: "mx-auto mt-[6vh] max-h-[88vh] w-[calc(100%_-_2rem)] max-w-4xl rounded-xl border border-gray-300 bg-white p-0 shadow-xl",
      script: dialog_outside_click("close me")
    ) do
      header class: "flex items-center justify-between gap-4 border-b border-gray-200 px-5 py-4" do
        h2 r(".title").t, class: "m-0 text-base font-semibold text-gray-900"
        button(
          r("common.close").t,
          type: "button",
          class: "cursor-pointer border-0 bg-transparent p-0 text-sm text-gray-500 hover:text-gray-900",
          script: "on click close the closest <dialog/>"
        )
      end

      div id: "content-history-preview", class: "max-h-[72vh] overflow-y-auto p-5 sm:p-7"
    end
  end
end
