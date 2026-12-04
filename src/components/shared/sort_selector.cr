class Shared::SortSelector < BaseComponent
  needs paths : Hash(String, String)
  needs order_by : String
  needs id : String? = nil
  # 评论局部刷新时指定目标；社区导航不传，沿用外层的 HTMX 属性。
  needs target_id : String? = nil

  def render : Nil
    container_attrs = {"class" => "segmented-control p-0.5"}

    if (html_id = id)
      container_attrs["id"] = html_id
    end

    div container_attrs do
      [{r(".newest").t, "desc"}, {r(".top").t, "score"}, {r(".oldest").t, "asc"}].each do |title, order|
        classes = order_by == order ? "segmented-option segmented-option-active" : "segmented-option"
        path = paths[order]
        link_attrs = {"href" => path, "class" => "#{classes} px-2 py-0.5 text-xs"}

        if (target = target_id)
          link_attrs["hx-get"] = path
          link_attrs["hx-target"] = "##{target}"
          link_attrs["hx-swap"] = "outerHTML"
        end

        a title, link_attrs
      end
    end
  end
end
