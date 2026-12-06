module LearningReportsHelper
  # Shared Tailwind classes for the module and lesson report pages.
  def report_card_class = "bg-white border border-gray-200 rounded-xl shadow-sm dark:bg-gray-900 dark:border-gray-700"
  def report_card_heading_class = "flex items-center gap-2 px-5 py-3 border-b border-gray-200 text-base font-semibold text-gray-900 dark:border-gray-700 dark:text-gray-100"
  def report_th_class = "px-4 py-2 text-xs font-semibold uppercase tracking-wide text-gray-600 dark:text-gray-400"
  def report_empty_class = "px-5 py-4 text-sm text-gray-600 dark:text-gray-400"

  REPORT_TONES = {
    indigo: { icon: "bg-indigo-50 text-indigo-600 dark:bg-indigo-950 dark:text-indigo-300", bar: "bg-indigo-500" },
    sky: { icon: "bg-sky-50 text-sky-600 dark:bg-sky-950 dark:text-sky-300", bar: "bg-sky-500" },
    emerald: { icon: "bg-emerald-50 text-emerald-600 dark:bg-emerald-950 dark:text-emerald-300", bar: "bg-emerald-500" },
    amber: { icon: "bg-amber-50 text-amber-600 dark:bg-amber-950 dark:text-amber-300", bar: "bg-amber-400" }
  }.freeze

  # Heading inside a report card: icon plus title.
  def report_card_heading(icon, title)
    tag.h2(class: report_card_heading_class) do
      safe_join([ content_icon(icon, class_name: "text-indigo-600 dark:text-indigo-400"), tag.span(title) ])
    end
  end

  # One headline number. `percent` (0-100) draws a meter under the value.
  def report_stat_tile(icon:, label:, value:, tone: :indigo, hint: nil, percent: nil)
    colours = REPORT_TONES.fetch(tone)
    tag.div(class: "#{report_card_class} flex flex-col gap-3 p-4") do
      safe_join([
        tag.div(class: "flex items-center gap-2") do
          safe_join([
            tag.span(content_icon(icon, size_class: "h-5 w-5"), class: "flex h-9 w-9 shrink-0 items-center justify-center rounded-lg #{colours[:icon]}"),
            tag.span(label, class: "text-xs font-semibold uppercase tracking-wide text-gray-600 dark:text-gray-400")
          ])
        end,
        tag.div(value, class: "text-3xl font-semibold tabular-nums text-gray-900 dark:text-gray-100"),
        (report_meter(percent, tone:) if percent),
        (tag.p(hint, class: "text-xs text-gray-500 dark:text-gray-400") if hint)
      ].compact)
    end
  end

  # A thin horizontal bar for a 0-100 value.
  def report_meter(percent, tone: :indigo, size_class: "h-1.5")
    width = percent.to_f.clamp(0, 100)
    tag.div(class: "#{size_class} w-full overflow-hidden rounded-full bg-gray-100 dark:bg-gray-800", "aria-hidden": "true") do
      tag.div(class: "h-full rounded-full #{REPORT_TONES.fetch(tone)[:bar]}", style: "width: #{width}%")
    end
  end

  def report_number(value, precision: 1)
    value.nil? ? "—" : number_with_precision(value, precision:, strip_insignificant_zeros: true)
  end

  def report_percent(value)
    value.nil? ? "—" : "#{report_number(value)}%"
  end

  def admin_report_context?
    controller_path.start_with?("admin/")
  end

  def learning_course_report_path(course)
    admin_report_context? ? report_admin_course_path(course) : report_course_path(course)
  end

  def learning_lesson_report_path(course, lesson, **options)
    admin_report_context? ? report_admin_course_lesson_path(course, lesson, **options) : report_course_lesson_path(course, lesson, **options)
  end

  def learning_question_report_path(course, lesson, question, **query)
    if admin_report_context?
      question_report_admin_course_lesson_path(course, lesson, question, **query)
    else
      question_report_course_lesson_path(course, lesson, question, **query)
    end
  end

  def learning_marking_queue_path(**query)
    admin_report_context? ? admin_marking_queue_path(**query) : marking_queue_path(**query)
  end

  def learning_answer_score_path(answer)
    return admin_question_answer_score_path(answer) if admin_report_context?

    lesson = answer.question.lesson
    course_lesson_question_answer_score_path(lesson.course, lesson, answer)
  end

  def learning_report_user(user)
    return user.email unless admin_report_context?

    link_to user.email, admin_user_path(user), class: "text-indigo-600 hover:underline"
  end
end
