class Docs::Header < BaseComponent
  needs doc : Doc
  needs title : String
  needs subtitle : String?
  needs view_count : Int32

  def render : Nil
    header class: "doc-page-header" do
      h1 class: "doc-page-title" do
        text title
      end

      if (msg = subtitle)
        para class: "doc-page-subtitle" do
          text msg
        end
      end

      div class: "doc-page-meta" do
        render_doc_info
        render_reactions
      end
    end
  end

  private def render_doc_info : Nil
    div class: "doc-page-meta-text" do
      local_time(
        doc.created_at,
        r("doc_layout.created_at").t(time: time_in_zone(doc.created_at))
      )

      if (modified_at = doc.content_updated_at)
        text " | "
        local_time(
          modified_at,
          r("doc_layout.updated_at").t(time: time_in_zone(modified_at))
        )
      end

      if view_count > 0
        text " | "
        text r("common.view_count").t(count: view_count)
      end

      text " | "
      mount(
        Shared::ScoreCard,
        id: "doc-#{doc.id}-score",
        score: doc.score,
        compact: true
      )
    end
  end

  private def render_reactions : Nil
    me = current_user

    selected_reaction_types = if me.nil?
                                [] of String
                              else
                                ReactionQuery.new.user_id(me.id).doc_id(doc.id).map &.reaction_type
                              end

    div class: "doc-page-reactions" do
      mount(
        Shared::ReactionButtons,
        reaction_counts_hash: Hash(String, Int32).from_json(doc.reaction_counts.to_json),
        doc_id: doc.id,
        selected_reaction_types: selected_reaction_types
      )
    end
  end
end
