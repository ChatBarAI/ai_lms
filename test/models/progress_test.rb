require "test_helper"

class ProgressTest < ActiveSupport::TestCase
  test "fixture is valid" do
    assert progresses(:student_intro).valid?
  end

  test "score numericality bounds" do
    p = progresses(:student_intro)
    p.score = -1
    assert_not p.valid?
    p.score = 101
    assert_not p.valid?
    p.score = 50
    assert p.valid?
  end

  test "enrollment+lesson uniqueness" do
    dup = Progress.new(enrollment: enrollments(:student_in_algebra), lesson: lessons(:intro))
    assert_not dup.valid?
  end

  test "stamps completed_at on transition to completed" do
    p = progresses(:student_intro)
    assert_nil p.completed_at
    p.status = :completed
    p.save!
    assert_not_nil p.reload.completed_at
  end

  test "does not overwrite an existing completed_at" do
    p = progresses(:student_intro)
    earlier = 1.year.ago
    p.update!(status: :completed, completed_at: earlier)
    p.update!(score: 90)
    assert_in_delta earlier.to_f, p.reload.completed_at.to_f, 1.0
  end

  test "content-only progress follows materials and completes without a quiz score" do
    progress = content_progress
    first = add_material(progress.lesson)
    second = add_material(progress.lesson)
    add_material(progress.lesson, required: false)
    assert_equal 0, progress.completion_percentage

    acknowledge(first, progress)
    progress.refresh_material_progress!
    assert progress.in_progress?
    assert_equal 50, progress.completion_percentage

    acknowledge(second, progress)
    progress.refresh_material_progress!
    assert progress.reload.completed?
    assert_equal 100, progress.completion_percentage
    assert_not_nil progress.completed_at
    assert_nil progress.score
    assert_empty progress.quiz_attempts
  end

  test "materials contribute twenty percent when a quiz exists" do
    progress = progresses(:student_intro)
    material = add_material(progress.lesson)
    acknowledge(material, progress)
    progress.refresh_material_progress!

    assert progress.in_progress?
    assert_equal 20, progress.completion_percentage
    progress.update!(score: 50)
    assert_equal 60, progress.completion_percentage
    progress.update!(status: :completed)
    assert_equal 100, progress.completion_percentage
    assert_equal 50, progress.score
  end

  test "quiz-only progress gives the quiz all the weight" do
    progress = progresses(:student_intro)
    progress.update!(score: 40)
    assert_equal 40, progress.completion_percentage
  end

  test "lessons with only optional materials complete after all are acknowledged" do
    progress = content_progress
    material = add_material(progress.lesson, required: false)
    acknowledge(material, progress)
    progress.refresh_material_progress!
    assert progress.completed?
  end

  test "adding a required material keeps credit for optional materials already read" do
    progress = content_progress
    read = add_material(progress.lesson, required: false)
    add_material(progress.lesson, required: false)
    acknowledge(read, progress)
    progress.refresh_material_progress!
    assert_equal 50, progress.completion_percentage

    required = add_material(progress.lesson)
    progress.lesson.lesson_materials.reset
    assert_equal 50, progress.completion_percentage
    assert progress.in_progress?

    acknowledge(required, progress)
    progress.refresh_material_progress!
    assert progress.reload.completed?
  end

  test "optional reading counts alongside required materials but is never needed for completion" do
    progress = content_progress
    required = add_material(progress.lesson)
    optional = add_material(progress.lesson, required: false)

    acknowledge(optional, progress)
    progress.refresh_material_progress!
    assert_equal 50, progress.completion_percentage
    assert progress.in_progress?

    acknowledge(required, progress)
    progress.refresh_material_progress!
    assert progress.reload.completed?
  end

  test "required materials alone complete a lesson that also has unread optional ones" do
    progress = content_progress
    required = add_material(progress.lesson)
    add_material(progress.lesson, required: false)

    acknowledge(required, progress)
    progress.refresh_material_progress!
    assert progress.reload.completed?
  end

  test "empty lessons need explicit completion and other enrollments do not count" do
    progress = content_progress
    progress.refresh_material_progress!
    assert progress.not_started?

    material = add_material(progress.lesson)
    other = Enrollment.create!(user: users(:other_student), course: progress.lesson.course)
    LessonMaterialAcknowledgement.create!(lesson_material: material, enrollment: other)
    progress.refresh_material_progress!
    assert progress.not_started?
    assert_equal 0, progress.completion_percentage
  end

  test "a passing score completes the lesson only once required materials are done" do
    progress = progresses(:student_intro)
    material = progress.lesson.lesson_materials.create!(title: "Watch", kind: :html, body: "x", required: true)

    assert_equal :in_progress, progress.status_for_score(100)

    LessonMaterialAcknowledgement.create!(lesson_material: material, enrollment: progress.enrollment)
    assert_equal :completed, progress.status_for_score(100)
    assert_equal :in_progress, progress.status_for_score(0)
  end

  test "acknowledging the last required material completes a lesson whose quiz was already passed" do
    progress = progresses(:student_intro)
    progress.update!(status: :in_progress, score: 100)
    material = progress.lesson.lesson_materials.create!(title: "Watch", kind: :html, body: "x", required: true)
    LessonMaterialAcknowledgement.create!(lesson_material: material, enrollment: progress.enrollment)

    progress.refresh_material_progress!

    assert progress.reload.completed?
  end

  test "acknowledging materials does not complete a lesson whose quiz was failed" do
    progress = progresses(:student_intro)
    progress.update!(status: :in_progress, score: 0)
    material = progress.lesson.lesson_materials.create!(title: "Watch", kind: :html, body: "x", required: true)
    LessonMaterialAcknowledgement.create!(lesson_material: material, enrollment: progress.enrollment)

    progress.refresh_material_progress!

    assert progress.reload.in_progress?
  end

  private

  def content_progress
    lesson = courses(:algebra).lessons.create!(title: "Reading", position: 99, published_at: Time.current)
    enrollments(:student_in_algebra).progresses.create!(lesson: lesson)
  end

  def add_material(lesson, required: true)
    lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this", required: required)
  end

  def acknowledge(material, progress)
    LessonMaterialAcknowledgement.create!(lesson_material: material, enrollment: progress.enrollment)
  end
end

class ProgressOverdueScoringTest < ActiveSupport::TestCase
  setup do
    @lesson = lessons(:intro)
    @lesson.update!(cbai_api_key: "test-key")
    @enrollment = enrollments(:student_in_algebra)
    @progress = progresses(:student_intro)
    questions(:intro_q1).update!(kind: :free_text)
    @answer = QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "Two")
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q2), answer_text: "4")
    @progress.update!(status: :in_progress, score: nil, scoring_submitted_at: 1.hour.ago, scoring_error: "timed out")
  end

  def pending_attempt(submitted_at)
    @progress.quiz_attempts.create!(enrollment: @enrollment, lesson: @lesson, attempt_number: @progress.next_attempt_number,
                                    status: :pending, submitted_at: submitted_at)
  end

  test "hands answers stuck with the AI to a human marker without failing them" do
    attempt = pending_attempt((ScoringCleanupJob::OVERDUE_AFTER + 1.minute).ago)

    assert @progress.recover_overdue_scoring!

    assert @answer.reload.manual_review?
    assert_nil @answer.ai_score
    assert_nil @progress.reload.scoring_error
    assert attempt.reload.pending?
    assert_includes QuestionAnswer.awaiting_human, @answer

    ManualAnswerScorer.call(@answer, 7)
    assert attempt.reload.scored?
    assert_not_nil @progress.reload.score
  end

  test "finalizes an attempt whose answers were all scored before the worker stopped" do
    attempt = pending_attempt((ScoringCleanupJob::OVERDUE_AFTER + 1.minute).ago)
    @answer.update!(ai_score: 8, scored_at: Time.current)

    assert @progress.recover_overdue_scoring!

    assert attempt.reload.scored?
    assert_not_nil @progress.reload.score
  end

  test "leaves an attempt that is still within the retry window" do
    attempt = pending_attempt((ScoringCleanupJob::OVERDUE_AFTER - 1.minute).ago)

    assert_not @progress.recover_overdue_scoring!

    assert_not @answer.reload.manual_review?
    assert attempt.reload.pending?
  end

  test "does nothing while answers already wait for a human marker" do
    pending_attempt((ScoringCleanupJob::OVERDUE_AFTER + 1.minute).ago)
    @answer.update!(manual_review: true)

    assert_not @progress.recover_overdue_scoring!
  end

  test "ignores an overdue attempt that is no longer the latest" do
    pending_attempt(2.hours.ago).update!(status: :scored, score: 50, completed_at: 2.hours.ago)
    pending_attempt(1.minute.ago)

    assert_not @progress.recover_overdue_scoring!
    assert_not @answer.reload.manual_review?
  end

  test "recovers stuck progresses by lesson" do
    pending_attempt((ScoringCleanupJob::OVERDUE_AFTER + 1.minute).ago)

    Progress.recover_overdue_scoring!([ @lesson.id ])

    assert @answer.reload.manual_review?
  end
end
