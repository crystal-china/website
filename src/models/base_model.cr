abstract class BaseModel < Avram::Model
  macro inherited
    # 复用同一张表的查询，只读取当前模型声明的字段。
    def self.from_query(*, source : Avram::Queryable(T)) : BaseQuery forall T
      BaseQuery.new_with_existing_query(
        source.query.clone.select(column_names)
      )
    end
  end

  def self.database : Avram::Database.class
    AppDatabase
  end
end
