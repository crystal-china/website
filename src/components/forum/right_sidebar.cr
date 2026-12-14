class Forum::RightSidebar < BaseComponent
  def render(&) : Nil
    aside class: "absolute top-0 left-full ml-6 hidden w-56 min-[100rem]:block" do
      div class: "desktop-sidebar w-56 space-y-4" do
        yield
      end
    end
  end
end
