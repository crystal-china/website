require "../spec_helper"
require "../../tasks/db/seed/required_data"

describe Db::Seed::RequiredData do
  around_each do |example|
    previous_email = User.super_admin_email
    previous_password = ENV["SUPER_ADMIN_PASSWORD"]?
    User.super_admin_email = ""
    ENV.delete("SUPER_ADMIN_PASSWORD")

    example.run
  ensure
    User.super_admin_email = previous_email if previous_email

    if previous_password
      ENV["SUPER_ADMIN_PASSWORD"] = previous_password
    else
      ENV.delete("SUPER_ADMIN_PASSWORD")
    end
  end

  it "requires both an email and an initial password to create a super administrator" do
    ENV["SUPER_ADMIN_PASSWORD"] = "initial-password"
    Db::Seed::RequiredData.new.call
    UserQuery.new.any?.should be_false

    User.super_admin_email = "seed-admin@example.com"
    ENV.delete("SUPER_ADMIN_PASSWORD")
    Db::Seed::RequiredData.new.call
    UserQuery.new.any?.should be_false

    ENV["SUPER_ADMIN_PASSWORD"] = "   "
    Db::Seed::RequiredData.new.call
    UserQuery.new.any?.should be_false
  end

  it "creates the configured account with an encrypted password and does not reset it when rerun" do
    User.super_admin_email = "seed-admin@example.com"
    ENV["SUPER_ADMIN_PASSWORD"] = "initial-password"
    Db::Seed::RequiredData.new.call
    user = UserQuery.new.email("seed-admin@example.com").first

    user.login_name.should eq("admin")
    user.super_admin?.should be_true
    user.role.member?.should be_true
    user.encrypted_password.should_not eq("initial-password")
    Authentic.correct_password?(user, "initial-password").should be_true

    ENV["SUPER_ADMIN_PASSWORD"] = "different-password"
    Db::Seed::RequiredData.new.call

    UserQuery.new.select_count.should eq(1)
    user.reload.encrypted_password.should eq(user.encrypted_password)
  end

  it "preserves an existing account with the configured email" do
    user = UserFactory.create &.email("existing-admin@example.com")
    User.super_admin_email = user.email
    ENV["SUPER_ADMIN_PASSWORD"] = "initial-password"
    Db::Seed::RequiredData.new.call

    UserQuery.new.select_count.should eq(1)
    user.reload.login_name.should eq(user.login_name)
    user.reload.encrypted_password.should eq(user.encrypted_password)
  end

  it "seeds an empty database and preserves existing configuration when rerun" do
    AppDatabase.truncate
    Db::Seed::RequiredData.new.call

    space = Space::BaseQuery.find(Space::DEFAULT_ID)
    nodes = NodeQuery.new.id.asc_order.results

    space.slug.should eq("default")
    space.topics_count.should eq(0)
    nodes.map(&.slug).should eq(["general", "help", "news", "projects", "learning", "jobs"])
    nodes.each(&.topics_count.should(eq(0)))
    UserQuery.new.any?.should be_false
    TopicQuery.new.any?.should be_false

    space = Space::SaveOperation.update!(
      space,
      name: "保留的站点名称",
      slug: "local-space"
    )

    node = SaveNode.update!(
      nodes.first,
      name: "保留的节点名称",
      slug: "discussion",
      summary: "保留的节点简介",
      color: "#0284c7",
      position: 17
    )

    NodeQuery.new.id(nodes.last.id).delete

    node_ids = NodeQuery.new.id.asc_order.map(&.id)

    Db::Seed::RequiredData.new.call

    Space::BaseQuery.new.select_count.should eq(1)
    NodeQuery.new.id.asc_order.map(&.id).should eq(node_ids)
    space.reload.name.should eq(space.name)
    space.reload.slug.should eq(space.slug)
    space.reload.updated_at.should eq(space.updated_at)
    node.reload.name.should eq(node.name)
    node.reload.slug.should eq(node.slug)
    node.reload.summary.should eq(node.summary)
    node.reload.color.should eq(node.color)
    node.reload.position.should eq(node.position)
    node.reload.updated_at.should eq(node.updated_at)
  end
end
