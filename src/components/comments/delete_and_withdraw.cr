class Comments::DeleteAndWithdraw < BaseComponent
  needs comment : Comment

  def render : Nil
    me = current_user

    return if me.nil? || (me.id != comment.user_id && !me.admin?)

    span(
      id: "comment-#{comment.id}-delete-and-withdraw",
      class: "inline-flex flex-wrap items-center gap-1"
    ) do
      list_id = comment.root_id ? "comment-#{comment.root_id}-replies-list" : "comments"
      delete_target_id = comment.root_id ? "comment-#{comment.root_id}-replies" : "comments"
      hx_swap = "outerHTML"
      opts = {
        type:       "button",
        class:      "icon-action-button",
        hx_include: "##{list_id}-order-by",
        hx_swap:    "#{hx_swap} swap:1s",
      }

      if !comment.withdrawn?
        button(
          opts,
          title: r(".withdraw").t,
          hx_post: Htmx::Comments::Withdraw.with(id: comment.id).path,
          hx_target: "#comment-#{comment.id}-body"
        ) do
          img(
            src: asset("svgs/comments/withdraw.svg"),
            alt: r(".withdraw").t,
            class: "icon-action-image"
          )
        end
      end

      if me.admin? || comment.deletable?
        button(
          opts,
          title: r("common.delete").t,
          class: "icon-action-button icon-action-danger ml-2",
          hx_delete: Htmx::Comments::Delete.with(id: comment.id).path,
          hx_target: "##{delete_target_id}",
          hx_confirm: me.admin? ? r(".confirm_delete_branch").t : r(".confirm_delete").t
        ) do
          img(
            src: asset("svgs/notifications/delete.svg"),
            alt: r("common.delete").t,
            class: "h-4 w-4 brightness-80"
          )
        end
      end
    end
  end
end
