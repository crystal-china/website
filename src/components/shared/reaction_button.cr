class Shared::ReactionButton < BaseComponent
  needs comment_id : Int64?
  needs doc_id : Int64?
  needs reaction_counts : Hash(String, Int32)
  needs reacted_types : Array(String)

  def render : Nil
    reaction_counts.each do |(emoji, count)|
      primary = emoji.in?({"❤️", "👍", "👎"})
      kind = primary ? "reaction-button-primary" : "reaction-button-secondary"
      state =
        if emoji.in?(reacted_types)
          "reaction-button-selected"
        elsif count == 0
          "reaction-button-empty"
        else
          ""
        end
      group_end = emoji == "👎" ? "mr-2" : ""
      config = {
        class: "reaction-button #{kind} #{state} #{group_end}",
        type:  "button",
      }

      if current_user
        hx_values =
          if comment_id
            %({"reaction_type": "#{emoji}", "comment_id": #{comment_id.not_nil!}})
          else
            %({"reaction_type": "#{emoji}", "doc_id": #{doc_id.not_nil!}})
          end

        config = config.merge(
          {
            hx_patch:  Htmx::Reaction.path_without_query_params,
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
