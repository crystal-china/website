require "../spec_helper"

private class ComponentUserIdentity < BaseComponent
  needs label : String

  def render : Nil
    span "#{label}:#{current_user.try(&.login_name) || "guest"}"
  end

  def render(&) : Nil
    render
    yield label
  end
end

private class ComponentUserNested < BaseComponent
  def render : Nil
    mount ComponentUserIdentity, label: "nested"
  end
end

private class PlainLuckyComponent < Lucky::BaseComponent
  needs label : String

  def render : Nil
    span label
  end
end

private class ComponentUserParent < BaseComponent
  needs alternate_user : User

  def render : Nil
    mount ComponentUserIdentity, label: "inherited"
    mount ComponentUserNested
    mount ComponentUserIdentity, label: "alternate", current_user: alternate_user
    mount ComponentUserIdentity, label: "anonymous", current_user: nil
    mount PlainLuckyComponent, label: "plain"

    mount ComponentUserIdentity, "block" do |label|
      text "yielded:#{label}"
    end
  end
end

private class ComponentUserAction
  include Lucky::Renderable
  include CurrentUserComponents

  getter current_user : User?
  getter context : HTTP::Server::Context

  def initialize(@current_user, @context)
  end
end

describe CurrentUserComponents do
  it "inherits users through nested mounts while preserving explicit overrides, positional arguments and blocks" do
    user = UserFactory.create
    alternate = UserFactory.create
    html = ComponentUserParent.new(
      alternate_user: alternate,
      current_user: user
    ).context(time_zone_context).render_to_string

    html.should contain("inherited:#{user.login_name}")
    html.should contain("nested:#{user.login_name}")
    html.should contain("alternate:#{alternate.login_name}")
    html.should contain("anonymous:guest")
    html.should contain("block:#{user.login_name}")
    html.should contain("yielded:block")
    html.should contain("<span>plain</span>")
  end

  it "inherits guest access without falling back to another request's user" do
    user = UserFactory.create
    alternate = UserFactory.create
    context = time_zone_context
    signed_in = ComponentUserAction.new(user, context)
    guest = ComponentUserAction.new(nil, time_zone_context)

    signed_in.component(ComponentUserIdentity, label: "signed-in").body.should eq("<span>signed-in:#{user.login_name}</span>")
    guest.component(ComponentUserIdentity, label: "guest").body.should eq("<span>guest:guest</span>")
    signed_in.component(ComponentUserIdentity, label: "anonymous", current_user: nil).body.should eq("<span>anonymous:guest</span>")
    signed_in.component(ComponentUserIdentity, label: "alternate", current_user: alternate).body.should eq("<span>alternate:#{alternate.login_name}</span>")
    signed_in.component(ComponentUserIdentity, label: "signed-in-again").body.should eq("<span>signed-in-again:#{user.login_name}</span>")
  end

  it "preserves component response status and propagates explicitly supplied users into nested components" do
    user = UserFactory.create
    alternate = UserFactory.create
    action = ComponentUserAction.new(user, time_zone_context)
    response = action.component(
      ComponentUserNested,
      status: HTTP::Status::ACCEPTED,
      current_user: alternate
    )

    response.status.should eq(202)
    response.body.to_s.should contain("nested:#{alternate.login_name}")
    created = action.component(ComponentUserIdentity, 201, label: "created")
    created.status.should eq(201)
    created.body.should eq("<span>created:#{user.login_name}</span>")

    accepted = action.component(ComponentUserIdentity, status: HTTP::Status::ACCEPTED, label: "accepted")
    accepted.status.should eq(202)
    accepted.body.should eq("<span>accepted:#{user.login_name}</span>")

    default = action.component(ComponentUserIdentity, label: "default")
    default.status.should eq(200)
    default.body.should eq("<span>default:#{user.login_name}</span>")
    action.component(PlainLuckyComponent, label: "plain").body.should eq("<span>plain</span>")
  end
end
