# Shared pieces of the Navigator page (app/views/navigator).
module NavigatorHelper
  NAVIGATOR_LAYERS = [
    { key: "subject", icon: :subject, tint: "bg-amber-50 dark:bg-amber-900/25" },
    { key: "course", icon: :course, tint: "bg-indigo-50 dark:bg-indigo-950/50" },
    { key: "lesson", icon: :lesson, tint: "bg-indigo-100 dark:bg-indigo-900/40" },
    { key: "inside", icon: :materials, tint: "bg-indigo-200 dark:bg-indigo-800/50" }
  ].freeze

  # A selectable card. Selected: indigo border and ring. Keyboard focus rings the
  # whole card (has-[button:focus-visible]), not just the select button inside it.
  NAVIGATOR_CARD = "group/card relative flex h-full flex-col rounded-lg border border-gray-200 bg-white text-left " \
                   "shadow-sm transition dark:border-gray-700 dark:bg-gray-900 has-[[aria-pressed=true]]:border-indigo-500 " \
                   "has-[[aria-pressed=true]]:ring-2 has-[[aria-pressed=true]]:ring-indigo-400/60 " \
                   "has-[button:focus-visible]:outline-2 has-[button:focus-visible]:outline-offset-2 " \
                   "has-[button:focus-visible]:outline-indigo-500".freeze
  NAVIGATOR_SELECT_BUTTON = "flex flex-1 cursor-pointer flex-col items-start gap-1 rounded-lg p-3 text-left focus:outline-none".freeze
  # Shown only on the selected card. Invisible (not hidden) on the others, so every card keeps
  # the same height and a layer never changes height when the selection moves.
  NAVIGATOR_OPEN_LINK = "invisible mx-3 mb-3 inline-flex items-center gap-1 self-start rounded-full bg-indigo-600 px-3 py-1 " \
                        "text-xs font-semibold text-white hover:bg-indigo-700 group-has-[[aria-pressed=true]]/card:visible".freeze
  NAVIGATOR_TILE = "flex w-40 shrink-0 snap-start flex-col gap-0.5 rounded-lg border border-gray-200 bg-white p-3 text-xs " \
                   "shadow-sm dark:border-gray-700 dark:bg-gray-900".freeze

  def navigator_layers(navigator)
    NAVIGATOR_LAYERS.reject { |layer| layer[:key] == "subject" && !navigator.subjects_enabled? }
  end

  # Cover image URL for a course or lesson preview, or nil.
  def navigator_cover_url(record)
    url_for(image_variant(record.cover_image, :gallery)) if record.cover_image.attached?
  end

  # What a layer shows for a parent, e.g. "4 modules in Leading with Empathy".
  # parent is nil for subjects, a Subject for courses, a Course for lessons and a Lesson for "inside".
  def navigator_caption(level, parent: nil, count: nil)
    case level
    when "subject" then t("navigator.captions.subjects", count:, **terms)
    when "course"
      parent ? t("navigator.captions.courses", count:, name: parent.name, **terms) :
        t("navigator.captions.all_courses", count:, **terms)
    when "lesson" then t("navigator.captions.lessons", count:, name: parent.title, **terms)
    when "inside" then t("navigator.captions.inside", name: parent.title)
    end
  end

  # The captions for the starting selection, one per layer.
  def navigator_start_captions(navigator, subject, course, lesson)
    {
      "subject" => navigator_caption("subject", count: navigator.subjects.size),
      "course" => navigator_caption("course", parent: subject, count: navigator.courses_for(subject).size),
      "lesson" => (course ? navigator_caption("lesson", parent: course, count: navigator.path_for(course).lessons.size) : ""),
      "inside" => (lesson ? navigator_caption("inside", parent: lesson) : "")
    }
  end
end
