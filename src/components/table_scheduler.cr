class TableScheduler < BaseComponent
  needs year : Int32
  needs month : Int32

  def render : Nil
    location = Time::Location.load("Asia/Shanghai")
    month_start = Time.local(
      year,
      month,
      1,
      location: location
    )
    month_end = month_start.at_end_of_month
    today = Time.local(location: location).to_s("%Y-%m-%d")
    records_by_date = HourlyAvailabilityQuery
      .new
      .date.gte(month_start.to_s("%Y-%m-%d"))
      .date.lte(month_end.to_s("%Y-%m-%d"))
      .results
      .group_by(&.date)

    div class: "table-container" do
      table do
        render_table_header
        render_day_rows(
          location: location,
          last_day: month_end.day,
          today: today,
          records_by_date: records_by_date
        )
      end
    end
  end

  private def render_table_header : Nil
    caption do
      h3 r(".schedule_title").t(year: year.to_s, month: month.to_s)
    end

    thead do
      tr do
        th r(".date_hour").t, class: "text-[10px]"
        th "09:00"
        th "10:00"
        th "11:00"
        th "12:00"
        th "13:00"
        th "14:00"
        th "15:00"
        th "16:00"
        th "17:00"
      end
    end
  end

  private def render_day_rows(
    *,
    location : Time::Location,
    last_day : Int32,
    today : String,
    records_by_date : Hash(String, Array(HourlyAvailability)),
  ) : Nil
    tbody do
      (1..last_day).each do |date_number|
        date = Time.local(
          year,
          month,
          date_number,
          location: location
        ).to_s("%Y-%m-%d")

        render_day_row(
          date_number: date_number,
          disabled: today > date,
          records: records_by_date.fetch(date, [] of HourlyAvailability)
        )
      end
    end
  end

  private def render_day_row(*, date_number : Int32, disabled : Bool, records : Array(HourlyAvailability)) : Nil
    tr class: disabled ? "disabled" : "" do
      td date_number

      records.sort_by(&.hour).each do |record|
        mount(
          TableSchedulerCell,
          date: record.date,
          hour: record.hour,
          available: record.available,
          comment: record.comment,
        )
      end
    end
  end
end
