module MarkdownInfoBox
  def self.info_node?(*, node : Markd::Node) : Bool
    node.type.code_block? && node.fence_language == "info"
  end

  def self.convert(node : Markd::Node, options : Markd::Options, formatter : Tartrazine::Formatter) : Nil
    node.type = :html_block
    node.text = <<-HTML
    <div class="box info">
      <strong class="titlebar block">💡 小提示</strong>
      #{Markd.to_html(node.text, options: options, formatter: formatter)}
    </div>
    HTML
  end
end
