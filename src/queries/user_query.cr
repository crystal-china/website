class UserQuery < User::BaseQuery
  include Avram::SoftDelete::Query

  # 筛选未封禁、未软删除的账号，与 User#available? 对应。
  def available : self
    banned_at.is_nil.only_kept
  end

  def with_login_name(value : String) : self
    where("login_name_lower = lower(?)", value)
  end

  def with_login_name_prefix(prefix : String) : self
    where("login_name_lower LIKE lower(?)", "#{SqlLike.escape(prefix)}%")
  end

  def with_login_names(values : Array(String)) : self
    return where("FALSE") if values.empty?

    placeholders = Array.new(values.size, "lower(?)").join(", ")

    where("login_name_lower IN (#{placeholders})", args: values)
  end
end
