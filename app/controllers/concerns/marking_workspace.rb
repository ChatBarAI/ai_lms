# Loads the marking queue: every lesson with unscored free-text answers, plus
# the answers themselves for lessons that must be marked by hand, so markers
# can score directly from the queue instead of digging through each report.
module MarkingWorkspace
  extend ActiveSupport::Concern

  ANSWERS_PER_LESSON = 20

  private

  def load_marking_queue(scope)
    @lesson_filter = params[:lesson].presence && scope.find_by(id: params[:lesson])
    scope = scope.where(id: @lesson_filter.id) if @lesson_filter
    manual = QuestionAnswer.awaiting_human
    automatic = QuestionAnswer.awaiting_ai
    # Hand stuck AI answers to a marker before listing them, so they show as
    # markable even if the student never returns to the lesson.
    Progress.recover_overdue_scoring!(automatic.where(questions: { lesson_id: scope.select(:id) }).distinct.pluck("questions.lesson_id"))
    @manual_lessons = scope.marking_queue(manual).includes(:course, :marking_ai_model_configuration).to_a
    @ai_lessons = scope.marking_queue(automatic).includes(:course).to_a
    @ai_scoring_errors = load_ai_scoring_errors(automatic, @ai_lessons)

    @pending_answers = oldest_pending_answers(manual, @manual_lessons.map(&:id))
      .preload(enrollment: :user, question: { lesson: :course })
      .order("question_answers.updated_at, question_answers.id")
      .group_by { |answer| answer.question.lesson_id }
  end

  def load_ai_scoring_errors(automatic, ai_lessons)
    return {} if ai_lessons.empty?

    automatic.where(questions: { lesson_id: ai_lessons.map(&:id) })
      .where.not(scoring_error: [ nil, "" ])
      .order("questions.lesson_id, question_answers.updated_at DESC, question_answers.id DESC")
      .pluck(Arel.sql("DISTINCT ON (questions.lesson_id) questions.lesson_id"), :scoring_error).to_h
  end

  # The oldest ANSWERS_PER_LESSON pending answers per lesson, capped in SQL so
  # a lesson with thousands of answers still loads only one batch. Marked
  # answers drop out, so the next batch moves up without pagination.
  def oldest_pending_answers(manual, lesson_ids)
    ranked = manual
      .where(questions: { lesson_id: lesson_ids })
      .select("question_answers.id, ROW_NUMBER() OVER (PARTITION BY questions.lesson_id ORDER BY question_answers.updated_at, question_answers.id) AS position")

    QuestionAnswer.where(id: QuestionAnswer.unscoped.from(ranked, :ranked).where("ranked.position <= ?", ANSWERS_PER_LESSON).select("ranked.id"))
  end
end
