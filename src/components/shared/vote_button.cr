class Shared::VoteButton < BaseComponent
  needs comment_id : Int64?
  needs doc_id : Int64?
  needs vote_counts : Hash(String, Int32)
  needs voted_types : Array(String)

  def render : Nil
    vote_counts.each do |(emoji, count)|
      gray = count == 0 ? "grayscale-[50%] text-gray-300" : ""
      voted = emoji.in?(voted_types) ? "border-black bg-white" : "border-transparent"
      config = {
        class: "vote-button #{gray} #{voted}",
        type:  "button",
      }

      if current_user
        hx_values = if comment_id
                      %({"vote_type": "#{emoji}", "comment_id": #{comment_id.not_nil!}})
                    else
                      %({"vote_type": "#{emoji}", "doc_id": #{doc_id.not_nil!}})
                    end

        config = config.merge(
          {
            hx_patch:  Htmx::Vote.path_without_query_params,
            hx_vals:   hx_values,
            hx_target: "closest div",
          },
        )
      end

      button(config) do
        span emoji, class: "inline-block leading-none"
        span count, class: "inline-block leading-none"
      end
    end
  end
end
