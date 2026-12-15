module TerminologyHelper
  # Returns a hash of terminology interpolations for use with `t(...)`.
  # Example:
  #   = t(".edit", **terms)
  # where the locale entry is: "Edit %{lesson_l}".
  #
  # Title-case variants (%{lesson}, %{lessons}, %{course}, ...) come from
  # `Model.model_name.human` so changing `activerecord.models.lesson.one`
  # cascades through the whole UI. Lowercase variants are derived for use
  # mid-sentence.
  #
  # Most languages write mid-sentence nouns in lowercase. German
  # capitalises all nouns, so there %{course_l} must stay "Kurs"
  # ("Zurück zum Kurs", never "Zurück zum kurs").
  KEEP_CAPITALISED_LOCALES = %i[de].freeze

  def terms
    @_terms ||= begin
      lesson_one    = Lesson.model_name.human(count: 1)
      lesson_other  = Lesson.model_name.human(count: 2)
      course_one    = Course.model_name.human(count: 1)
      course_other  = Course.model_name.human(count: 2)
      subject_one   = Subject.model_name.human(count: 1)
      subject_other = Subject.model_name.human(count: 2)
      quiz_one      = I18n.t("activerecord.models.quiz.one", default: "Quiz")
      quiz_other    = I18n.t("activerecord.models.quiz.other", default: "Quizzes")
      {
        lesson:     lesson_one,
        lessons:    lesson_other,
        lesson_l:   mid_sentence(lesson_one),
        lessons_l:  mid_sentence(lesson_other),
        course:     course_one,
        courses:    course_other,
        course_l:   mid_sentence(course_one),
        courses_l:  mid_sentence(course_other),
        subject:    subject_one,
        subjects:   subject_other,
        subject_l:  mid_sentence(subject_one),
        subjects_l: mid_sentence(subject_other),
        quiz:       quiz_one,
        quizzes:    quiz_other,
        quiz_l:     mid_sentence(quiz_one),
        quizzes_l:  mid_sentence(quiz_other)
      }
    end
  end

  private

  # Lowercases a model name for mid-sentence use, but only in locales where
  # that is grammatical. Languages that capitalise nouns (e.g. German) keep
  # the term as translated.
  def mid_sentence(term)
    return term if KEEP_CAPITALISED_LOCALES.include?(I18n.locale)

    term.downcase
  end
end
