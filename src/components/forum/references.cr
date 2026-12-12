class Forum::References < BaseComponent
  needs references : Array(TopicReference)
  needs pages : Lucky::Paginator

  def render : Nil
    return if pages.item_count.zero?

    section class: "my-8 rounded-xl border border-gray-200 bg-gray-50 px-5 py-4" do
      h2 r(".title").t(count: pages.item_count), class: "m-0 text-sm font-semibold text-gray-900"

      ul class: "mt-3 mb-0 list-none space-y-3 p-0" do
        references.each do |reference|
          render_reference(reference: reference)
        end
      end

      mount Shared::Pagination, pages: pages
    end
  end

  private def render_reference(*, reference : TopicReference) : Nil
    if (source = reference.source_topic)
      author = source.user
      path = Forum::Show.with(id: source.id).path
      source_prefix = r(".from_topic").t
      source_label = "##{source.id} #{source.title}"
    else
      comment = reference.source_comment.not_nil!
      author = comment.user
      path = Comments::Show.with(id: comment.id).path
      source_prefix = r(".from_comment").t
      source_label = "##{comment.id}"
    end

    li class: "flex flex-wrap items-center gap-x-1.5 gap-y-1 text-sm text-gray-600" do
      mount(
        Shared::UserName,
        user: author,
        show_login_name: false
      )

      text source_prefix

      a(
        source_label,
        href: path,
        class: "min-w-0 break-words text-sky-700 no-underline hover:underline"
      )
      text r(".referenced_this_topic").t
      local_time(
        reference.created_at,
        relative_time(reference.created_at),
        class: "text-xs text-gray-400"
      )
    end
  end
end
