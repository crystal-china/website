require "../spec_helper"

describe "User management" do
  around_each do |example|
    previous_email = User.super_admin_email
    User.super_admin_email = "root-management@example.com"

    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      example.run
    end
  ensure
    if previous_email
      User.super_admin_email = previous_email
    end
  end

  it "separates environment super administrators from database administrators" do
    root = UserFactory.create &.email("root-management@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create

    root.super_admin?.should be_true
    root.admin?.should be_true
    root.role.member?.should be_true
    admin.super_admin?.should be_false
    admin.admin?.should be_true
    member.admin?.should be_false
    (User.super_admin_email == "root-management@example.com").should be_true
    (User.super_admin_email == "ROOT-Management@example.com").should be_false
    (User.super_admin_email == " root-management@example.com ").should be_false
  end

  it "has no super administrators when the configured email is empty" do
    User.super_admin_email = ""

    (User.super_admin_email == "root-management@example.com").should be_false

    admin = UserFactory.create &.role(User::Role::Admin)

    admin.super_admin?.should be_false
    admin.admin?.should be_true
  end

  it "uses the initialized email rather than rereading the environment" do
    previous_email = ENV["SUPER_ADMIN_EMAIL"]?
    ENV["SUPER_ADMIN_EMAIL"] = "changed-after-startup@example.com"

    (User.super_admin_email == "root-management@example.com").should be_true
    (User.super_admin_email == "changed-after-startup@example.com").should be_false
  ensure
    if previous_email
      ENV["SUPER_ADMIN_EMAIL"] = previous_email
    else
      ENV.delete("SUPER_ADMIN_EMAIL")
    end
  end

  it "protects super administrators, peer administrators and the acting account" do
    root = UserFactory.create &.email("root-management@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)
    peer = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create

    UserPolicy.new(root, admin).change_role?.should be_true
    UserPolicy.new(root, admin).ban?.should be_true
    UserPolicy.new(root, member).delete?.should be_true
    UserPolicy.new(admin, member).update?.should be_true
    UserPolicy.new(admin, member).ban?.should be_true
    UserPolicy.new(admin, member).delete?.should be_true
    UserPolicy.new(admin, member).change_role?.should be_false
    UserPolicy.new(member, admin).update?.should be_false
    UserPolicy.new(member, member).update?.should be_true

    {admin, member}.each do |actor|
      UserPolicy.new(actor, actor).ban?.should be_false
      UserPolicy.new(actor, actor).delete?.should be_false
      UserPolicy.new(actor, root).update?.should be_false
      UserPolicy.new(actor, root).change_role?.should be_false
      UserPolicy.new(actor, root).ban?.should be_false
      UserPolicy.new(actor, root).delete?.should be_false
    end

    UserPolicy.new(root, root).update?.should be_true
    UserPolicy.new(root, root).change_role?.should be_false
    UserPolicy.new(root, root).ban?.should be_false
    UserPolicy.new(root, root).delete?.should be_false

    UserPolicy.new(admin, peer).update?.should be_false
    UserPolicy.new(admin, peer).remove_password?.should be_false
    UserPolicy.new(admin, peer).ban?.should be_false
    UserPolicy.new(admin, peer).delete?.should be_false
  end

  it "grants and revokes only the ordinary administrator role, invalidating old credentials" do
    root = UserFactory.create &.email("root-management@example.com")
    member = UserFactory.create
    token = UserToken.generate(member)
    original_version = member.session_version
    response = ApiClient.new.post("/admin/users/#{member.id}/role?role=admin&backdoor_user_id=#{root.id}")
    updated = member.reload
    audit = UserAuditQuery.new.user_id(member.id).first

    response.status_code.should eq(200)
    response.headers.has_key?("Location").should be_false
    response.body.should contain("admin-user-#{member.id}")
    response.body.should contain("#page-flash")
    updated.role.admin?.should be_true
    updated.super_admin?.should be_false
    updated.session_version.should_not eq(original_version)
    UserToken.decode_user(token).should be_nil
    audit.kind.role_changed?.should be_true
    audit.actor_id.should eq(root.id)
    audit.from.should eq("member")
    audit.to.should eq("admin")

    SetUserRole.run!(user_id: member.id, actor: root, role: User::Role::Admin)

    UserAuditQuery.new.user_id(member.id).select_count.should eq(1)
    member.reload.session_version.should eq(updated.session_version)

    response = ApiClient.new.post("/admin/users/#{member.id}/role?role=super_admin&backdoor_user_id=#{root.id}")

    response.status_code.should eq(400)
    member.reload.role.admin?.should be_true

    response = ApiClient.new.post("/admin/users/#{member.id}/role?role=member&backdoor_user_id=#{root.id}")

    response.status_code.should eq(200)
    member.reload.admin?.should be_false
    UserAuditQuery.new.user_id(member.id).select_count.should eq(2)
  end

  it "rejects forged management requests and protects credentials outside the management list" do
    root = UserFactory.create &.email("root-management@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)
    peer = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create
    client = ApiClient.new

    client.post("/admin/users/#{member.id}/role?role=admin&backdoor_user_id=#{admin.id}").status_code.should eq(404)
    client.post("/admin/users/#{root.id}/ban?banned=true&backdoor_user_id=#{admin.id}").status_code.should eq(403)
    client.delete("/admin/users/#{peer.id}?backdoor_user_id=#{admin.id}").status_code.should eq(403)
    client.delete("/admin/users/#{root.id}?backdoor_user_id=#{root.id}").status_code.should eq(403)
    client.post("/admin/users/#{admin.id}/ban?banned=true&backdoor_user_id=#{admin.id}").status_code.should eq(403)
    client.get("/users/#{peer.id}/edit?backdoor_user_id=#{admin.id}").status_code.should eq(404)
    client.put("/users/#{root.id}?backdoor_user_id=#{admin.id}", user: {nickname: "Hijacked"}).status_code.should eq(404)
    client.delete("/admin/users/#{peer.id}/remove_password?backdoor_user_id=#{admin.id}").status_code.should eq(404)

    UpdateUser.update(peer, actor_id: admin.id, nickname: "Hijacked") do |operation, updated|
      operation.saved?.should be_false
      updated.nickname.should eq(peer.nickname)
    end

    RemoveUserPassword.update(peer, actor_id: admin.id) do |operation, updated|
      operation.saved?.should be_false
      updated.encrypted_password.should eq(peer.encrypted_password)
    end

    root.reload.nickname.should eq(root.nickname)
    peer.reload.encrypted_password.should eq(peer.encrypted_password)
    UserAuditQuery.new.any?.should be_false
  end

  it "keeps server-controlled role and account state out of the profile form whitelist" do
    member = UserFactory.create
    response = ApiClient.new.put(
      "/users/#{member.id}?backdoor_user_id=#{member.id}",
      user: {nickname: "New nickname", role: "1", banned_at: Time.utc.to_rfc3339, soft_deleted_at: Time.utc.to_rfc3339}
    )
    updated = member.reload

    response.status_code.should eq(200)
    updated.nickname.should eq("New nickname")
    updated.role.member?.should be_true
    updated.available?.should be_true
  end

  it "invalidates browser sessions and API tokens when banning, and does not revive them on unban" do
    admin = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create
    token = UserToken.generate(member)
    signed_in = ApiClient.new.post("/sign_in", user: {login: member.login_name, password: "password"})
    headers = HTTP::Headers.new

    HTTP::Cookies.from_server_headers(signed_in.headers).add_request_headers(headers)

    browser = ApiClient.new.headers(Cookie: headers["Cookie"])
    response = ApiClient.new.post("/admin/users/#{member.id}/ban?banned=true&backdoor_user_id=#{admin.id}")
    banned = member.reload

    response.status_code.should eq(200)
    banned.banned?.should be_true
    banned.role.member?.should be_true
    browser.get("/user_audits").status_code.should eq(303)
    UserToken.decode_user(token).should be_nil

    BanOrUnbanUser.run!(user_id: member.id, actor: admin, banned: true)

    UserAuditQuery.new.user_id(member.id).kind(UserAudit::Kind::Banned).select_count.should eq(1)
    member.reload.session_version.should eq(banned.session_version)

    SignInUser.run(login: member.email, password: "password") do |operation, user|
      user.should be_nil
      operation.errors[:login].should eq([Rosetta.find("validations.credentials_incorrect").t])
    end

    RequestPasswordReset.run(email: member.email) do |operation, user|
      user.should be_nil
      operation.errors[:email].should_not be_empty
    end

    ResetPassword.update(banned, password: "new-password", password_confirmation: "new-password") do |operation, user|
      operation.saved?.should be_false
      user.encrypted_password.should eq(banned.encrypted_password)
    end

    response = ApiClient.new.post("/admin/users/#{member.id}/ban?banned=false&backdoor_user_id=#{admin.id}")
    unbanned = member.reload

    response.status_code.should eq(200)
    unbanned.available?.should be_true
    unbanned.session_version.should_not eq(banned.session_version)
    UserToken.decode_user(token).should be_nil
    browser.get("/user_audits").status_code.should eq(303)
    UserToken.decode_user_id(UserToken.generate(unbanned)).should eq(member.id)

    events = UserAuditQuery.new.user_id(member.id).id.desc_order.results

    events.first.kind.unbanned?.should be_true
    events[1].kind.banned?.should be_true
    events.first.actor_id.should eq(admin.id)
  end

  it "soft-deletes the account while keeping its topics, comments, author associations and audit history" do
    admin = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create
    node = SaveNode.create!(name: "Kept content", slug: "kept-content", summary: "Retained discussions", color: "#16a34a", position: 0)
    topic = CreateTopic.create!(user_id: member.id, node_id: node.id, title: "Retained topic", content: "Topic body")
    comment = CreateComment.create!(user_id: member.id, comment_section_id: CommentSectionQuery.new.topic_id(topic.id).first.id, content: "Retained comment")
    token = UserToken.generate(member)
    response = ApiClient.new.delete("/admin/users/#{member.id}?backdoor_user_id=#{admin.id}")
    deleted = member.reload

    response.status_code.should eq(200)
    deleted.soft_deleted?.should be_true
    deleted.available?.should be_false
    UserQuery.new.id(member.id).first.id.should eq(member.id)
    UserQuery.new.only_kept.id(member.id).none?.should be_true
    UserQuery.new.only_soft_deleted.id(member.id).first.id.should eq(member.id)
    UserQuery.new.only_kept.with_soft_deleted.id(member.id).first.id.should eq(member.id)
    deleted.email.should eq(member.email)
    deleted.login_name.should eq(member.login_name)
    TopicQuery.new.id(topic.id).preload_user.first.user.id.should eq(member.id)
    CommentQuery.new.publicly_visible_comments.id(comment.id).preload_user.first.user.id.should eq(member.id)
    ApiClient.new.get(Forum::Show.with(id: topic.id).path).status_code.should eq(200)
    ApiClient.new.get(Users::Show.with(login_name: member.login_name).path).status_code.should eq(404)
    UserToken.decode_user(token).should be_nil
    UserAuditQuery.new.user_id(member.id).kind(UserAudit::Kind::Deleted).first.actor_id.should eq(admin.id)

    SignInUser.run(login: member.email, password: "password") do |_, user|
      user.should be_nil
    end

    expect_raises(Avram::RecordNotFoundError) do
      BanOrUnbanUser.run!(user_id: member.id, actor: admin, banned: false)
    end
  end

  it "raises for nonexistent management targets without creating audit events" do
    root = UserFactory.create &.email("root-management@example.com")
    events_count = UserAuditQuery.new.select_count

    expect_raises(Avram::RecordNotFoundError) do
      SetUserRole.run!(user_id: 0_i64, actor: root, role: User::Role::Admin)
    end

    expect_raises(Avram::RecordNotFoundError) do
      BanOrUnbanUser.run!(user_id: 0_i64, actor: root, banned: true)
    end

    expect_raises(Avram::RecordNotFoundError) do
      DeleteUser.run!(user_id: 0_i64, actor: root)
    end

    UserAuditQuery.new.select_count.should eq(events_count)
  end

  it "does not trust an outdated actor object after its administrator role has been revoked" do
    root = UserFactory.create &.email("root-management@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create

    SetUserRole.run!(user_id: admin.id, actor: root, role: User::Role::Member)

    BanOrUnbanUser.run(user_id: member.id, actor: admin, banned: true) do |operation, user|
      operation.rejection_reason.not_nil!.actor_forbidden?.should be_true
      user.should be_nil
    end

    member.reload.banned?.should be_false
  end

  it "keeps an administrator's role when banning while preventing the banned actor from managing accounts" do
    root = UserFactory.create &.email("root-management@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create
    banned = BanOrUnbanUser.run!(user_id: admin.id, actor: root, banned: true).not_nil!

    banned.role.admin?.should be_true
    UserPolicy.new(banned, member).ban?.should be_false
    UserPolicy.new(banned, member).update?.should be_false

    unbanned = BanOrUnbanUser.run!(user_id: admin.id, actor: root, banned: false).not_nil!

    unbanned.role.admin?.should be_true
    UserPolicy.new(unbanned, member).ban?.should be_true
  end

  it "limits site settings to super administrators and hides unavailable actions" do
    root = UserFactory.create &.email("root-management@example.com")
    admin = UserFactory.create &.role(User::Role::Admin)
    peer = UserFactory.create &.role(User::Role::Admin)
    member = UserFactory.create
    response = ApiClient.new.get("/admin/users?backdoor_user_id=#{admin.id}")
    document = XML.parse_html(response.body)

    response.status_code.should eq(200)
    document.xpath_node("//aside//a[@href='/admin/settings']").should be_nil
    document.xpath_nodes("//button[contains(@hx-post, '/role?')]").should be_empty
    document.xpath_node("//tr[@id='admin-user-#{peer.id}']//button").should be_nil
    document.xpath_node("//tr[@id='admin-user-#{root.id}']//button").should be_nil
    document.xpath_node("//tr[@id='admin-user-#{member.id}']//button[@hx-delete]").should_not be_nil
    ApiClient.new.get("/admin/settings?backdoor_user_id=#{admin.id}").status_code.should eq(404)
    ApiClient.new.put("/admin/settings?backdoor_user_id=#{admin.id}").status_code.should eq(404)
    ApiClient.new.put("/admin/settings/mail?backdoor_user_id=#{admin.id}").status_code.should eq(404)
    ApiClient.new.get("/admin/settings?backdoor_user_id=#{root.id}").status_code.should eq(200)
  end

  it "does not let public signup claim an unregistered super administrator email" do
    SignUpUser.create(
      email: "root-management@example.com",
      login_name: "Impersonator",
      password: "password",
      password_confirmation: "password",
      captcha_code: "test"
    ) do |operation, user|
      operation.saved?.should be_false
      operation.errors[:email].should contain(Rosetta.find("avram.validate_uniqueness_of").t)
      user.should be_nil
    end
  end
end
