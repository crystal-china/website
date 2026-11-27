class Users::Follows::Delete < BrowserAction
  delete "/users/:user_id/follow" do
    me = current_user

    return head 403 if user_id.to_i64? == me.id

    user = UserQuery.new.id(user_id).first?

    return head 404 if user.nil?

    my_followed_user_query(user.id).delete

    component(
      Users::FollowButton,
      user: user,
      followed: false
    )
  end
end
