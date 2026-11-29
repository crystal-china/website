class CreateHourlyAvailabilities::V20250702180203 < Avram::Migrator::Migration::V1
  def migrate : Nil
    create :hourly_availabilities do
      primary_key id : Int64
      add date : String
      add hour : String
      add available : Bool, default: true
      add comment : String?

      add_timestamps
    end

    create_index :hourly_availabilities, [:date, :hour], unique: true
  end

  def rollback : Nil
    drop :hourly_availabilities
  end
end
