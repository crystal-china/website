# 统一判断操作者能否管理目标账号，供 Action、Operation 和按钮共用。
class UserPolicy
  def initialize(@actor : User, @target : User)
  end

  def update? : Bool
    return false if !@actor.available? || @target.soft_deleted?
    return true if @actor.id == @target.id

    manage_other_user?
  end

  def remove_password? : Bool
    @actor.admin? && update?
  end

  def change_role? : Bool
    @actor.available? && @actor.super_admin? && !@target.super_admin? && !@target.soft_deleted?
  end

  def ban? : Bool
    @actor.available? && !@target.soft_deleted? && @actor.id != @target.id && manage_other_user?
  end

  def delete? : Bool
    ban?
  end

  private def manage_other_user? : Bool
    return false if @target.super_admin?

    @actor.super_admin? || (@actor.admin? && !@target.admin?)
  end
end
