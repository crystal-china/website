class Shared::ReactionButtons < BaseComponent
  needs comment_id : Int64?
  needs doc_id : Int64?
  needs topic_id : Int64? = nil
  needs reaction_counts_hash : Hash(String, Int32)
  needs selected_reaction_types : Array(String)

  def render : Nil
    reaction_counts_hash.each do |(emoji, count)|
      primary = emoji.in?({"❤️", "👍", "👎"})
      kind = primary ? "reaction-button-primary" : "reaction-button-secondary"
      state = if emoji.in?(selected_reaction_types)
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
        hx_values = if comment_id
                      %({"reaction_type": "#{emoji}", "comment_id": #{comment_id.not_nil!}})
                    elsif doc_id
                      %({"reaction_type": "#{emoji}", "doc_id": #{doc_id.not_nil!}})
                    else
                      %({"reaction_type": "#{emoji}", "topic_id": #{topic_id.not_nil!}})
                    end

        config = config.merge(
          {
            hx_patch:  Htmx::Reaction.path_without_query_params,
            hx_vals:   hx_values,
            hx_target: "closest div",
          },
        )

        # 主题的表情按钮共用请求同步，响应分别更新表情区与得分。
        if topic_id
          config = config.merge(
            hx_swap: "none",
            # 包住整组表情按钮的 div
            hx_sync: "#topic-#{topic_id}-reactions:drop",
            hx_disable: "#topic-#{topic_id}-reactions button"
          )
        end
      end

      button(config) do
        span emoji, class: "inline-block leading-none"
        span count, class: "inline-block leading-none"
      end
    end
  end
end
