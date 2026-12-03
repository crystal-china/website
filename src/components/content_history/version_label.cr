class ContentHistory::VersionLabel < BaseComponent
  needs revision : ContentRevision

  def render : Nil
    if (editor = revision.editor)
      span r(".edited_by").t(name: editor.nickname)
    else
      span r(".unknown_editor").t
    end
  end
end
