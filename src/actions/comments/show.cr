class Comments::Show < CommentAction
  get "/comments/:id" do
    comment = CommentQuery.new.id(id).preload_comment_section(&.preload_doc).first?

    if comment.nil? || !comment_available?(comment)
      return html_with_status(
        Errors::ContentUnavailablePage,
        404,
        content_name: r("common.comment").t
      )
    end

    comment_section = comment.comment_section
    path = if (topic_id = comment_section.topic_id)
             Forum::Show.with(id: topic_id).path
           else
             comment_section.doc.not_nil!.path_index
           end

    redirect to: "#{path}?comment_id=#{comment.id}"
  end
end
