require "test_helper"

class LessonTest < ActiveSupport::TestCase
  test "valid fixture" do
    assert lessons(:intro).valid?
  end

  test "requires title and position" do
    # title: course present so position is auto-assigned, but title is still required
    l = Lesson.new(course: courses(:algebra))
    assert_not l.valid?
    assert_includes l.errors[:title], "can't be blank"

    # position: no course so assign_position is skipped, exposing the validation
    l2 = Lesson.new(title: "X")
    assert_not l2.valid?
    assert_includes l2.errors[:position], "can't be blank"
  end

  test "position must be non-negative integer" do
    l = Lesson.new(course: courses(:algebra), title: "X", position: -1)
    assert_not l.valid?
  end

  test "position must be unique within a course including draft lessons" do
    lesson = courses(:algebra).lessons.build(title: "Another lesson", position: lessons(:draft_lesson).position)

    assert_not lesson.valid?
    assert_includes lesson.errors[:position], "has already been taken"
  end

  test "position can be reused in another course and retained when editing" do
    assert_equal lessons(:intro).position, lessons(:physics_lesson).position
    assert lessons(:physics_lesson).valid?
    assert lessons(:intro).update(title: "Updated title")
  end

  test "existing duplicates must be corrected on their next save" do
    lesson = lessons(:advanced)
    lesson.update_columns(position: lessons(:intro).position)

    assert_not lesson.update(title: "Edited lesson")
    assert_includes lesson.errors[:position], "has already been taken"
    assert_equal lessons(:intro).position, lesson.reload.position
    assert lesson.update(position: 10)
  end

  test "published? checks published_at" do
    assert lessons(:intro).published?
    assert_not lessons(:draft_lesson).published?
  end

  test "published scope" do
    assert_includes Lesson.published, lessons(:intro)
    assert_not_includes Lesson.published, lessons(:draft_lesson)

    scheduled = Lesson.create!(
      course: courses(:algebra),
      title: "Scheduled Lesson",
      position: 99,
      published_at: 1.day.from_now
    )
    scheduled.body = "<p>Coming soon</p>"
    scheduled.save!

    assert_not scheduled.published?
    assert_not_includes Lesson.published, scheduled
  end

  test "material layout accepts the supported presentation options" do
    lesson = lessons(:intro)

    %w[stacked scroller].each do |layout|
      lesson.material_layout = layout
      assert lesson.valid?, "expected #{layout} to be valid"
      assert_equal layout, lesson.material_layout_or_default
    end

    lesson.material_layout = "unknown"
    assert_not lesson.valid?
    assert_equal "stacked", lesson.material_layout_or_default
  end

  test "lesson layout accepts page and slides" do
    lesson = lessons(:intro)
    assert_equal "page", lesson.lesson_layout_or_default
    assert_not lesson.slides_layout?

    lesson.lesson_layout = "slides"
    assert lesson.valid?
    assert lesson.slides_layout?

    lesson.lesson_layout = "unknown"
    assert_not lesson.valid?
    assert_equal "page", lesson.lesson_layout_or_default
  end

  test "body is ActionText rich text" do
    lesson = lessons(:intro)
    assert lesson.body.present?
    assert_includes lesson.body.to_s, "Welcome"
  end

  test "empty section order uses the existing presentation order" do
    lesson = lessons(:intro)
    assert_equal [], lesson.section_order
    assert_equal %w[introduction ai_tutor materials progress quiz_results quiz rating], lesson.effective_section_order
  end

  test "section order preserves selected positions and appends missing sections" do
    lesson = lessons(:intro)
    lesson.section_order = %w[progress introduction ai_tutor]

    assert lesson.valid?
    assert_equal %w[progress introduction ai_tutor materials quiz_results quiz rating], lesson.effective_section_order
    assert_equal %w[progress introduction ai_tutor], lesson.section_order
  end

  test "section order rejects duplicates unknown sections and non-array values" do
    lesson = lessons(:intro)
    [ %w[progress progress], [ "../admin/users" ], [ 1 ], [ nil ], { "progress" => 0 }, "progress", nil ].each do |value|
      lesson.section_order = value
      assert_not lesson.valid?, "expected #{value.inspect} to be invalid"
      assert lesson.errors[:section_order].any?
    end
  end

  test "effective section order safely renders stale or malformed saved data" do
    lesson = lessons(:intro)
    lesson.section_order = [ "progress", "retired_section", "progress", nil ]
    assert_equal %w[progress introduction ai_tutor materials quiz_results quiz rating], lesson.effective_section_order

    lesson.section_order = { "invalid" => true }
    assert_equal Lesson::DEFAULT_SECTION_ORDER, lesson.effective_section_order
  end

  test "cbai_display_mode validates against allowed values" do
    l = lessons(:intro)
    l.cbai_display_mode = "weird"
    assert_not l.valid?
    %w[popup drawer inline none].each do |mode|
      l.cbai_display_mode = mode
      assert l.valid?, "expected #{mode} to be valid"
    end
    l.cbai_display_mode = nil
    assert l.valid?, "blank should be allowed"
  end

  test "cbai_display_mode_or_default falls back to popup" do
    l = lessons(:intro)
    l.cbai_display_mode = nil
    assert_equal "popup", l.cbai_display_mode_or_default
    l.cbai_display_mode = "drawer"
    assert_equal "drawer", l.cbai_display_mode_or_default
    l.cbai_display_mode = "none"
    assert_equal "none", l.cbai_display_mode_or_default
    l.cbai_display_mode = "garbage"
    assert_equal "popup", l.cbai_display_mode_or_default
  end

  test "ai_tutor_provider validates against allowed values" do
    l = lessons(:intro)
    l.ai_tutor_provider = "weird"
    assert_not l.valid?

    %w[chatbar anam none].each do |provider|
      l.ai_tutor_provider = provider
      assert l.valid?, "expected #{provider} to be valid"
    end

    l.ai_tutor_provider = nil
    assert l.valid?, "blank should be allowed"
  end

  test "ai_tutor_provider_or_default falls back to chatbar" do
    l = lessons(:intro)

    l.ai_tutor_provider = nil
    assert_equal "chatbar", l.ai_tutor_provider_or_default

    l.ai_tutor_provider = "anam"
    assert_equal "anam", l.ai_tutor_provider_or_default

    l.ai_tutor_provider = "none"
    assert_equal "none", l.ai_tutor_provider_or_default

    l.ai_tutor_provider = "garbage"
    assert_equal "chatbar", l.ai_tutor_provider_or_default
  end

  test "cbai_enabled? requires token and non-none display mode" do
    l = lessons(:intro)
    l.ai_tutor_provider = "chatbar"
    l.cbai_token = "tok"
    l.cbai_display_mode = "popup"
    assert l.cbai_enabled?

    l.cbai_display_mode = "none"
    assert_not l.cbai_enabled?

    l.cbai_token = nil
    l.cbai_display_mode = "popup"
    assert_not l.cbai_enabled?

    l.ai_tutor_provider = "anam"
    l.cbai_token = "tok"
    assert_not l.cbai_enabled?

    l.ai_tutor_provider = "none"
    l.cbai_token = "tok"
    assert_not l.cbai_enabled?
  end

  test "anam_enabled? requires provider, creds and non-none display mode" do
    l = lessons(:intro)
    l.ai_tutor_provider = "anam"
    l.anam_api_key = "anam-key"
    l.anam_persona_id = "persona-id"
    l.cbai_display_mode = "popup"
    assert l.anam_enabled?

    l.cbai_display_mode = "none"
    assert_not l.anam_enabled?

    l.cbai_display_mode = "popup"
    l.anam_persona_id = nil
    assert_not l.anam_enabled?

    l.anam_persona_id = "persona-id"
    l.ai_tutor_provider = "chatbar"
    assert_not l.anam_enabled?

    l.ai_tutor_provider = "none"
    assert_not l.anam_enabled?
  end

  test "average_rating computes from ratings" do
    assert_equal 5.0, lessons(:intro).average_rating.to_f
  end

  test "intro_video rejects non-video content types" do
    lesson = lessons(:intro)
    lesson.intro_video.attach(io: StringIO.new("x"), filename: "x.txt", content_type: "text/plain")
    assert_not lesson.valid?
    assert lesson.errors[:intro_video].any?
  end

  test "poster_image rejects non-image content types" do
    lesson = lessons(:intro)
    lesson.poster_image.attach(io: StringIO.new("x"), filename: "x.txt", content_type: "text/plain")
    assert_not lesson.valid?
    assert lesson.errors[:poster_image].any?
  end

  test "questions_for_submission returns only submitted questions in retry mode" do
    lesson = lessons(:intro)
    lesson.update!(retry_incorrect_only: true)

    result = lesson.questions_for_submission(submitted_answer_ids: [ questions(:intro_q1).id ])

    assert_equal [ questions(:intro_q1).id ], result.pluck(:id)
  end

  test "quiz submission uses stored answers for unsubmitted retry questions" do
    lesson = lessons(:intro)
    lesson.update!(retry_incorrect_only: true)
    enrollment = enrollments(:student_in_algebra)

    QuestionAnswer.create!(
      enrollment: enrollment,
      question: questions(:intro_q2),
      answer_text: "4"
    )

    score = LessonQuizSubmissionService.new(
      lesson: lesson,
      enrollment: enrollment,
      answers: { questions(:intro_q1).id.to_s => "2" }
    ).call.fetch(:score)

    assert_equal 100.0, score
  end

  test "marking_queue lists lessons with pending free-text answers" do
    question = questions(:intro_q1)
    question.update!(kind: :free_text)
    QuestionAnswer.create!(
      enrollment: enrollments(:student_in_algebra),
      question: question,
      answer_text: "Needs review"
    )

    queued = Lesson.marking_queue.to_a

    assert_includes queued, lessons(:intro)
    assert queued.find { |lesson| lesson.id == lessons(:intro).id }.manual_marking?
  end

  test "marking_queue counts only answers from learners enrolled in the lesson's module" do
    question = questions(:intro_q1)
    question.update!(kind: :free_text)
    QuestionAnswer.create!(enrollment: enrollments(:student_in_algebra), question: question, answer_text: "Enrolled")
    outsider = Enrollment.create!(user: users(:other_student), course: lessons(:physics_lesson).course)
    QuestionAnswer.create!(enrollment: outsider, question: question, answer_text: "Not enrolled here")

    queued = Lesson.marking_queue.find { |lesson| lesson.id == lessons(:intro).id }

    assert_equal 1, queued.pending_free_text_answers_count
    assert_equal 1, queued.pending_learners_count
  end

  test "quiz submission scores true/false radio values against legacy answers" do
    lesson = lessons(:intro)
    questions(:intro_q1).update_columns(kind: Question.kinds[:true_false], correct_answer: "True.", choices: nil, points: nil)

    score = LessonQuizSubmissionService.new(
      lesson: lesson,
      enrollment: enrollments(:student_in_algebra),
      answers: { questions(:intro_q1).id.to_s => "true", questions(:intro_q2).id.to_s => "5" }
    ).call.fetch(:score)

    assert_equal 50.0, score
  end

  test "incorrect_questions_for treats a matching true/false answer as correct" do
    lesson = lessons(:intro)
    enrollment = enrollments(:student_in_algebra)
    questions(:intro_q1).update_columns(kind: Question.kinds[:true_false], correct_answer: "yes", choices: nil)
    QuestionAnswer.create!(enrollment: enrollment, question: questions(:intro_q1), answer_text: "true")
    QuestionAnswer.create!(enrollment: enrollment, question: questions(:intro_q2), answer_text: "5")

    assert_equal [ questions(:intro_q2) ], lesson.incorrect_questions_for(enrollment)
  end

  test "a course lesson layout overrides the lesson's own" do
    lesson = lessons(:intro)
    lesson.update!(lesson_layout: "page")
    assert_not lesson.lesson_layout_set_by_course?
    assert_equal "page", lesson.effective_lesson_layout

    lesson.course.update!(lesson_layout: "slides")
    lesson.reload
    assert lesson.lesson_layout_set_by_course?
    assert_equal "slides", lesson.effective_lesson_layout
    assert lesson.slides_layout?
  end
end
