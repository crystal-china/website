@[Rosetta::Translatable::Config(prefix: "comments.toolbar")]
class Comments::SortSelector < BaseComponent
  needs url : String
  needs target_id : String
  needs order_by : String

  def render : Nil
    div class: "segmented-control p-0.5" do
      [{r(".oldest").t, "asc"}, {r(".newest").t, "desc"}, {r(".top").t, "score"}].each do |title, order|
        classes = order_by == order ? "segmented-option segmented-option-active" : "segmented-option"
        path = "#{url}&order_by=#{order}"

        a(
          title,
          class: "#{classes} px-2 py-0.5 text-xs",
          href: path,
          hx_get: path,
          hx_target: "##{target_id}",
          hx_swap: "outerHTML"
        )
      end
    end
  end
end
