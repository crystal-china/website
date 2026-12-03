class Shared::ScoreCard < BaseComponent
  needs id : String
  needs score : Int32
  needs compact : Bool = false

  def render : Nil
    number_color =
      if score.zero?
        "text-gray-500"
      elsif score.negative?
        "text-red-700"
      else
        "text-black"
      end

    card_classes =
      if compact?
        "inline-flex shrink-0 flex-row-reverse items-center gap-1"
      else
        "app-panel mt-4 flex flex-col items-center gap-2 bg-gradient-to-br from-white to-gray-50 px-4 py-5"
      end
    icon_size = compact? ? "h-4 w-4" : "h-14 w-14"
    number_size = compact? ? "text-sm" : "text-3xl"

    div(
      id: id,
      class: card_classes,
      title: r(".help").t
    ) do
      img(
        src: asset("svgs/star.svg"),
        alt: r(".score").t,
        class: "#{icon_size} #{score.zero? ? "opacity-40" : "opacity-100"}"
      )

      span score, class: "#{number_size} leading-none font-semibold tracking-tight tabular-nums #{number_color}"
    end
  end
end
