class Comments::CardBody < BaseComponent
  needs formatter : Tartrazine::Formatter
  needs comment : Comment
  needs order_by : String
  needs show_update_success : Bool = false

  def render : Nil
    div(
      id: "comment-#{comment.id}-body",
      class: comment.withdrawn? ? "comment-withdrawn" : "comment-body"
    ) do
      if comment.withdrawn?
        render_withdrawn
      else
        render_content
      end
    end
  end

  private def render_withdrawn : Nil
    para r("common.comment_withdrawn").t, class: "m-0 text-sm text-gray-500"

    mount(
      Comments::CardControls,
      comment: comment,
      order_by: order_by,
    )
  end

  private def render_content : Nil
    mount(
      Comments::CardContent,
      formatter: formatter,
      comment: comment,
      show_update_success: show_update_success?,
    )

    me = current_user
    selected_reaction_types = me ? comment.reactions.map(&.reaction_type) : [] of String

    footer(
      id: "comment-#{comment.id}-footer",
      class: "mt-2 flex flex-wrap items-end justify-between gap-x-4 gap-y-3"
    ) do
      div class: "flex min-w-0 flex-wrap items-center gap-x-1 gap-y-2 text-sm" do
        mount(
          Shared::ReactionButtons,
          reaction_counts_hash: Hash(String, Int32).from_json(comment.reaction_counts.to_json),
          comment_id: comment.id,
          selected_reaction_types: selected_reaction_types
        )
      end

      mount(
        Comments::CardControls,
        comment: comment,
        order_by: order_by,
      )
    end
  end
end
