abstract class SuperAdminAction < AdminAction
  before require_super_admin

  private def require_super_admin : Lucky::Response | Lucky::ActionPipes::Continue
    return continue if current_user.super_admin?

    error_response(status: 404)
  end
end
