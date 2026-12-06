require "test_helper"

class LessonsHelperTest < ActionView::TestCase
  include TerminologyHelper

  test "lesson_position_label gives position and total" do
    lessons = [ lessons(:intro), lessons(:advanced), lessons(:draft_lesson) ]

    assert_equal "Lesson 1 of 3", lesson_position_label(lessons(:intro), lessons)
    assert_equal "Lesson 3 of 3", lesson_position_label(lessons(:draft_lesson), lessons)
  end

  test "lesson_position_label is nil when the lesson is not in the list" do
    assert_nil lesson_position_label(lessons(:draft_lesson), [ lessons(:intro), lessons(:advanced) ])
  end

  test "lesson_position_label follows renamed terminology" do
    I18n.backend.store_translations(:en, activerecord: { models: { lesson: { one: "Module" } } })
    lessons = [ lessons(:intro), lessons(:advanced) ]

    assert_equal "Module 2 of 2", lesson_position_label(lessons(:advanced), lessons)
  ensure
    I18n.backend.store_translations(:en, activerecord: { models: { lesson: { one: "Lesson" } } })
  end

  test "lesson_page_title puts the position before the title" do
    lessons = [ lessons(:intro), lessons(:advanced) ]

    assert_equal "Lesson 2 of 2: Quadratic equations", lesson_page_title(lessons(:advanced), lessons)
  end

  test "lesson_page_title is just the title when the lesson is not in the list" do
    assert_equal "Draft Lesson", lesson_page_title(lessons(:draft_lesson), [ lessons(:intro) ])
  end

  test "lesson_position_label is translated to German" do
    lessons = [ lessons(:intro), lessons(:advanced) ]

    I18n.with_locale(:de) do
      assert_equal "Lektion 2 von 2", lesson_position_label(lessons(:advanced), lessons)
    end
  end

  test "returns nil for blank or unrecognized URLs" do
    assert_nil lesson_video_embed(nil)
    assert_nil lesson_video_embed("")
    assert_nil lesson_video_embed("not a url")
    assert_nil lesson_video_embed("https://example.com/page")
  end

  test "embeds youtube watch URLs as iframe" do
    html = lesson_video_embed("https://www.youtube.com/watch?v=abc123")
    assert_includes html, "iframe"
    assert_includes html, "youtube.com/embed/abc123"
  end

  test "embeds youtu.be short URLs as iframe" do
    html = lesson_video_embed("https://youtu.be/abc123")
    assert_includes html, "youtube.com/embed/abc123"
    assert_includes html, 'referrerpolicy="strict-origin-when-cross-origin"'
  end

  test "embeds common youtube URL variants as iframe" do
    urls = [
      "https://www.youtube.com/embed/abc123?si=share-token",
      "https://www.youtube.com/shorts/abc123?feature=share",
      "https://www.youtube.com/live/abc123",
      "https://music.youtube.com/watch?v=abc123",
      "https://www.youtube-nocookie.com/embed/abc123"
    ]

    urls.each do |url|
      assert_includes lesson_video_embed(url), "youtube.com/embed/abc123", url
    end
  end

  test "does not embed an invalid youtube video ID" do
    assert_nil lesson_video_embed("https://www.youtube.com/embed/not%2Fa%2Fvideo")
  end

  test "embeds vimeo URLs as iframe" do
    html = lesson_video_embed("https://vimeo.com/12345")
    assert_includes html, "player.vimeo.com/video/12345"
  end

  test "embeds direct mp4 as video tag" do
    html = lesson_video_embed("https://example.com/clip.mp4")
    assert_includes html, "<video"
    assert_includes html, "controls"
  end

  test "embeds direct video URLs that have query parameters" do
    html = lesson_video_embed("https://example.com/clip.mp4?token=abc123")
    assert_includes html, "<video"
    assert_includes html, "clip.mp4?token=abc123"
  end

  test "adds poster to video tag when poster_url given" do
    html = lesson_video_embed("https://example.com/clip.mp4", poster_url: "/poster.png")
    assert_includes html, 'poster="/poster.png"'
  end

  test "renders click-to-play wrapper for iframe when poster_url given" do
    html = lesson_video_embed("https://www.youtube.com/watch?v=abc123", poster_url: "/poster.png")
    assert_includes html, "data-lesson-video-poster"
    assert_includes html, "/poster.png"
    assert_includes html, "autoplay=1"
    # no iframe rendered until user clicks
    assert_not_includes html, "<iframe"
  end

  test "current video summary for uploaded video" do
    lesson = lessons(:intro)
    lesson.intro_video.attach(io: StringIO.new("x"), filename: "x.mp4", content_type: "video/mp4")
    summary = lesson_current_video_summary(lesson)
    assert_equal "Uploaded file", summary[:label]
  end

  test "current video summary for external URL" do
    lesson = lessons(:intro)
    lesson.update!(video_url: "https://example.com/x.mp4")
    summary = lesson_current_video_summary(lesson)
    assert_equal "External URL", summary[:label]
  end

  test "current video summary nil when no video" do
    assert_nil lesson_current_video_summary(lessons(:intro))
  end

  test "quiz answer result labels auto marked answers" do
    answer = QuestionAnswer.new(question: questions(:intro_q1), answer_text: "2")
    result = quiz_answer_result(answer, lessons(:intro))

    assert_equal "Correct", result[:label]
    assert_includes result[:classes], "green"
  end

  test "quiz answer result labels ai marked answers" do
    question = questions(:intro_q_free)
    question.kind = :free_text
    answer = QuestionAnswer.new(question: question, answer_text: "Order does not matter.", ai_score: 9)
    result = quiz_answer_result(answer, lessons(:advanced))

    assert_equal "Marked 9/10", result[:label]
    assert_includes result[:classes], "green"
  end

  test "quiz answer correct helper follows question type" do
    assert quiz_answer_correct?(QuestionAnswer.new(question: questions(:intro_q1), answer_text: "2"), lessons(:intro))
    assert_not quiz_answer_correct?(QuestionAnswer.new(question: questions(:intro_q1), answer_text: "wrong"), lessons(:intro))

    question = questions(:intro_q_free)
    question.kind = :free_text
    assert quiz_answer_correct?(QuestionAnswer.new(question: question, answer_text: "ok", ai_score: 9), lessons(:advanced))
    assert_not quiz_answer_correct?(QuestionAnswer.new(question: question, answer_text: "weak", ai_score: 1), lessons(:advanced))
  end

  test "quiz answer helpers mark matching true/false answers correct" do
    question = questions(:intro_q1)
    question.update_columns(kind: Question.kinds[:true_false], correct_answer: "No", choices: nil)
    question.reload

    assert quiz_answer_correct?(QuestionAnswer.new(question: question, answer_text: "false"), lessons(:intro))
    assert_equal "Correct", quiz_answer_result(QuestionAnswer.new(question: question, answer_text: "false"), lessons(:intro))[:label]
    assert_equal "Incorrect", quiz_answer_result(QuestionAnswer.new(question: question, answer_text: "true"), lessons(:intro))[:label]
  end

  test "lesson_progress_ring draws no arc at 0%" do
    html = lesson_progress_ring(Struct.new(:completion_percentage).new(0.4))

    assert_equal 1, html.scan("<circle").size
    assert_includes html, ">0%<"
  end

  test "lesson_progress_ring arc length matches the percentage" do
    html = lesson_progress_ring(Struct.new(:completion_percentage).new(50))
    circ = (2 * Math::PI * 20).round(2)

    assert_equal 2, html.scan("<circle").size
    assert_includes html, %(stroke-dashoffset="#{(circ / 2).round(2)}")
    assert_not_includes html, "non-scaling-stroke"
  end

  test "material_engagement asks for video and ChatBar materials to be started" do
    assert_equal :video, material_engagement(LessonMaterial.new(kind: :video_url, url: "https://youtu.be/Hla6u6WpRE0"))
    assert_equal :video, material_engagement(LessonMaterial.new(kind: :video_url, url: "https://example.com/clip.mp4"))
    assert_equal :chatbar, material_engagement(LessonMaterial.new(kind: :chatbar, chatbar_token: "role-play"))
  end

  test "material_engagement is nil when there is nothing on the page to start" do
    assert_nil material_engagement(LessonMaterial.new(kind: :video_url, url: "https://example.com/watch/1"))
    assert_nil material_engagement(LessonMaterial.new(kind: :video_upload))
    assert_nil material_engagement(LessonMaterial.new(kind: :chatbar))
    assert_nil material_engagement(LessonMaterial.new(kind: :html, body: "x"))
  end
end
