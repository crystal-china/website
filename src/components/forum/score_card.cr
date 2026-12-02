class Forum::ScoreCard < BaseComponent
  needs topic_id : Int64
  needs score : Int32

  def render : Nil
    div(
      id: "topic-#{topic_id}-score",
      class: "app-panel mt-4 flex flex-col items-center gap-2 bg-gradient-to-br from-white to-gray-50 px-4 py-5",
      title: r(".help").t
    ) do
      img src: asset("svgs/score.svg"), alt: r(".score").t, class: "h-14 w-14"

      span score, class: "text-3xl leading-none font-semibold tracking-tight text-gray-900 tabular-nums"
    end
  end
end
