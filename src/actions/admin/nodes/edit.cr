class Admin::Nodes::Edit < AdminAction
  get "/admin/nodes/:id/edit" do
    node = NodeQuery.new.id(id).first?

    return head 404 if node.nil?

    html(
      Admin::Nodes::EditPage,
      node: node,
      operation: SaveNode.new(node)
    )
  end
end
