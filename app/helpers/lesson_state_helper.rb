# The round lesson badge (✓, padlock or the lesson number) shared by the home
# "Your path" panel, the Navigator, the course page lesson cards and the lesson
# sidebar. States come from LearningPath (see LearningPath#display_state):
# :completed, :in_progress, :current (up next), :locked and :open.
module LessonStateHelper
  LESSON_STATE_BADGE = {
    completed: "bg-emerald-500 text-white",
    in_progress: "bg-amber-400 text-indigo-950",
    current: "bg-amber-400 text-indigo-950 ring-2 ring-amber-200 dark:ring-amber-700",
    locked: "bg-gray-200 text-gray-500 dark:bg-gray-700 dark:text-gray-300",
    open: "border border-indigo-300 bg-white text-indigo-700 dark:bg-gray-800 dark:text-indigo-200"
  }.freeze

  # Colour classes for a state; nil (not started) counts as :open.
  def lesson_state_badge_class(state)
    LESSON_STATE_BADGE.fetch(state || :open)
  end

  # What goes inside the badge: ✓ when done, a padlock when locked, otherwise the number.
  def lesson_state_badge_content(state, number, label: nil)
    case state
    when :completed then "✓"
    when :locked then padlock_icon(label:, size_class: "h-3 w-3")
    else number.to_s
    end
  end

  # "Done", "Up next", "Locked"…; nil for a lesson not started yet.
  def lesson_state_label(state)
    t("learning_path.states.#{state}") if state
  end
end
