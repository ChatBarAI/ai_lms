require "test_helper"

class LessonsControllerTest < ActionDispatch::IntegrationTest
  test "editing a published lesson preserves completed progress and an issued certificate" do
    course = courses(:algebra)
    lesson = lessons(:intro)
    enrollment = enrollments(:student_in_algebra)
    material = lesson.lesson_materials.create!(title: "Pre-read", kind: :html, body: "<p>read this</p>")
    enrollment.lesson_material_acknowledgements.create!(lesson_material: material)
    QuestionAnswer.create!(enrollment: enrollment, question: questions(:intro_q1), answer_text: "2")
    course.lessons_required_for_completion.each do |required_lesson|
      enrollment.progresses.find_or_initialize_by(lesson: required_lesson)
        .update!(status: :completed, score: 80, completed_at: 1.week.ago)
    end
    sign_in users(:student)
    get course_certificate_path(course)
    assert_response :success
    certificate = Certificate.find_by!(user: users(:student), course: course)
    certificate_before = certificate.attributes
    progress_before = enrollment.progresses.order(:id).map(&:attributes)
    completed_at_before = enrollment.reload.completed_at
    assert_not_nil completed_at_before
    answers_before = enrollment.question_answers.order(:id).map(&:attributes)
    acknowledgements_before = enrollment.lesson_material_acknowledgements.order(:id).map(&:attributes)

    sign_out users(:student)
    sign_in users(:instructor)
    patch course_lesson_path(course, lesson), params: {
      lesson: { title: "Revised introduction", body: "Updated lesson content", pass_mark: 90 }
    }
    assert_redirected_to course_lesson_path(course, lesson)
    assert_equal "Revised introduction", lesson.reload.title
    assert_equal "Updated lesson content", lesson.body.to_plain_text
    assert_equal 90, lesson.pass_mark
    assert lesson.published?

    patch course_lesson_question_path(course, lesson, questions(:intro_q1)), params: {
      question: { prompt: "What is one plus one?", kind: "multiple_choice", correct_answer: "3", points: "1", choices_list: [ "1", "2", "3" ] }
    }
    assert_redirected_to course_lesson_questions_path(course, lesson)
    assert_equal "3", questions(:intro_q1).reload.correct_answer

    patch course_lesson_lesson_material_path(course, lesson, material), params: { lesson_material: { title: "Revised pre-read" } }
    assert_redirected_to edit_course_lesson_path(course, lesson)
    assert_equal "Revised pre-read", material.reload.title

    sign_out users(:instructor)
    sign_in users(:student)
    get course_lesson_path(course, lesson)
    assert_response :success
    assert_select "#lesson-course-sidebar [role='progressbar'][aria-valuenow='100']"
    assert_equal progress_before, enrollment.progresses.reload.order(:id).map(&:attributes)
    assert_equal completed_at_before, enrollment.reload.completed_at
    assert_equal answers_before, enrollment.question_answers.reload.order(:id).map(&:attributes)
    assert_equal acknowledgements_before, enrollment.lesson_material_acknowledgements.reload.order(:id).map(&:attributes)
    assert enrollment.fully_completed?
    assert_equal 100.0, enrollment.completion_percentage
    assert_includes Enrollment.completed, enrollment

    assert_no_difference "Certificate.count" do
      get course_certificate_path(course)
    end
    assert_response :success
    assert_equal certificate_before, certificate.reload.attributes
    assert_select "#certificate-preview", text: /#{Regexp.escape(certificate.token)}/
  end

  test "show published lesson anonymously" do
    get course_lesson_path(courses(:algebra), lessons(:intro))
    assert_response :success
  end

  test "lesson sidebar shows published lessons without exposing drafts" do
    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-course-sidebar[aria-hidden='true']"
    assert_select "#lesson-course-sidebar [data-controller='lesson-accordion']"
    assert_select "#lesson-course-sidebar a[aria-current='page']", text: /Intro to Algebra/
    assert_select "#lesson-sidebar-details-#{lessons(:intro).id}:not(.hidden)"
    assert_select "#lesson-sidebar-details-#{lessons(:advanced).id}.hidden"
    assert_match "Quadratic equations", response.body
    assert_no_match "Draft Lesson", response.body
  end

  test "lesson sidebar shows draft lessons to the course owner" do
    sign_in users(:instructor)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-course-sidebar", text: /Draft Lesson/
  end

  test "course owner previews the quiz without enrolling or completing required materials" do
    lesson = lessons(:intro)
    LessonMaterial.create!(lesson: lesson, title: "Reading", kind: :html, body: "Read me", required: true)
    sign_in users(:instructor)

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#lesson-quiz form[action='#{submit_quiz_course_lesson_path(courses(:algebra), lesson)}']"
    assert_no_match "Complete the required materials", response.body
    assert_no_match I18n.t("lessons.show.enrol_now"), response.body
  end

  test "unenrolled student still has to complete required materials before the quiz" do
    lesson = lessons(:intro)
    LessonMaterial.create!(lesson: lesson, title: "Reading", kind: :html, body: "Read me", required: true)
    sign_in users(:other_student)

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#lesson-quiz form", count: 0
    assert_match "Complete the required materials", response.body
    assert_match I18n.t("lessons.show.enrol_now"), response.body
  end

  test "lesson sidebar progress ignores draft lessons like enrollment completion" do
    enrollment = enrollments(:student_in_algebra)
    Progress.find_or_initialize_by(enrollment: enrollment, lesson: lessons(:intro)).update!(status: :completed)
    Progress.find_or_initialize_by(enrollment: enrollment, lesson: lessons(:advanced)).update!(status: :completed)
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-course-sidebar [role='progressbar'][aria-valuenow='100']"
    assert_equal 100.0, enrollment.completion_percentage
    assert enrollment.fully_completed?
  end

  test "show does not label incomplete quiz progress as completed" do
    progress = progresses(:student_intro)
    progress.update!(status: :not_started, completed_at: nil)
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-status span.text-green-700", count: 0
    assert_select "#lesson-status a[href=?]", course_lesson_path(courses(:algebra), lessons(:advanced)), count: 0
  end

  test "completed lesson links to the next published lesson in course order" do
    progresses(:student_intro).update!(status: :completed)
    lessons(:advanced).update!(position: 4)
    lessons(:draft_lesson).update!(position: 2)
    lessons(:advanced).update!(position: 3)
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-status a[href=?]", course_lesson_path(courses(:algebra), lessons(:advanced)), text: /Next lesson/
    assert_select "#lesson-status a[href=?]", course_lesson_path(courses(:algebra), lessons(:draft_lesson)), count: 0
  end

  test "last completed published lesson links back to the course" do
    enrollment = enrollments(:student_in_algebra)
    progresses(:student_intro).update!(status: :completed)
    enrollment.progresses.create!(lesson: lessons(:advanced), status: :completed)
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "#lesson-status a[href=?]", course_path(courses(:algebra))
    assert_select "#lesson-status #completion-summary" do
      assert_select "a[href=?]", course_certificate_path(courses(:algebra)), text: I18n.t("learning_completion.view_certificate")
      assert_select "a[href=?]", course_certificate_path(courses(:algebra), format: :pdf), text: I18n.t("learning_completion.download_pdf")
    end
    assert_select "#lesson-status a[href=?]", course_lesson_path(courses(:algebra), lessons(:draft_lesson)), count: 0
  end

  test "show private course lesson sends anonymous user to sign in" do
    get course_lesson_path(courses(:other_owner_course), lessons(:physics_lesson))
    assert_redirected_to new_user_session_path
  end

  test "show draft lesson sends anonymous user to sign in" do
    get course_lesson_path(courses(:algebra), lessons(:draft_lesson))
    assert_redirected_to new_user_session_path
  end

  test "edit shows breadcrumb with subject, course and lesson position" do
    sign_in users(:instructor)

    get edit_course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav#lesson-breadcrumb" do
      assert_select "a[href=?]", subject_path(subjects(:math)), text: "Mathematics"
      assert_select "a[href=?]", course_path(courses(:algebra)), text: "Algebra"
      assert_select "[aria-current='page']", text: /Lesson 2 of 3\s*·\s*Quadratic equations/
    end
  end

  test "edit opens every collapsible section by default" do
    sign_in users(:admin)

    get edit_course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    sections = css_select("[data-controller~='collapsible']").to_h do |section|
      [ section.at_css("h2").text.squish[/\A(Intro video|Materials|Questions|Lesson details)/], section["data-expanded"] ]
    end
    assert_equal({ "Intro video" => "true", "Materials" => "true", "Questions" => "true", "Lesson details" => "true" }, sections)
  end

  test "update lesson button shows saving text while submitting" do
    sign_in users(:instructor)

    get edit_course_lesson_path(courses(:algebra), lessons(:intro))

    assert_select "input[type=submit][value='Update Lesson'][data-turbo-submits-with=?]", I18n.t("lessons.form.saving")
  end

  test "quiz form submits once with submitting text in both layouts" do
    sign_in users(:instructor)
    lesson = lessons(:intro)

    Lesson::QUIZ_LAYOUTS.each do |layout|
      lesson.update_column(:quiz_layout, layout)

      get course_lesson_path(courses(:algebra), lesson)

      assert_select "#lesson-quiz form[data-controller~='submit-once'][data-submit-once-label-value=?]", I18n.t("lessons.quiz.submitting"), { count: 1 }, "quiz layout #{layout}"
    end
  end

  test "edit breadcrumb counts the draft for its owner like the sidebar" do
    sign_in users(:instructor)

    get edit_course_lesson_path(courses(:algebra), lessons(:draft_lesson))

    assert_response :success
    assert_select "nav#lesson-breadcrumb [aria-current='page']", text: /Lesson 3 of 3\s*·\s*Draft Lesson/
  end

  test "edit breadcrumb hides the subject when the course has none" do
    courses(:algebra).update!(subject: nil)
    sign_in users(:instructor)

    get edit_course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav#lesson-breadcrumb a", count: 1
    assert_select "nav#lesson-breadcrumb a[href=?]", course_path(courses(:algebra))
    assert_select "nav#lesson-breadcrumb li", count: 2
  end

  test "show breadcrumb numbers published lessons only for visitors" do
    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav#lesson-breadcrumb a[href=?]", course_path(courses(:algebra)), text: "Algebra"
    assert_select "nav#lesson-breadcrumb [aria-current='page']", text: /Lesson 2 of 2\s*·\s*Quadratic equations/
  end

  test "show breadcrumb number matches the Progress sidebar number" do
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav#lesson-breadcrumb [aria-current='page']", text: /Lesson 2 of 2/
    assert_select "#lesson-course-sidebar a[aria-current='page'] > span:first-child", text: "2"
  end

  test "show breadcrumb counts drafts for the course owner" do
    sign_in users(:instructor)

    get course_lesson_path(courses(:algebra), lessons(:draft_lesson))

    assert_response :success
    assert_select "nav#lesson-breadcrumb [aria-current='page']", text: /Lesson 3 of 3/
  end

  test "edit breadcrumb hides the subject when subjects are turned off" do
    SiteSetting.current.update!(subjects_enabled: false)
    sign_in users(:instructor)

    get edit_course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav#lesson-breadcrumb a", count: 1
    assert_select "nav#lesson-breadcrumb li", count: 2
  end

  test "edit tab title shows the lesson position and title" do
    sign_in users(:instructor)

    get edit_course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "title", "Edit · Lesson 2 of 3: Quadratic equations"
  end

  test "show tab title shows the lesson position and title" do
    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "title", "Lesson 2 of 2: Quadratic equations"
  end

  test "owner can edit draft lesson" do
    sign_in users(:instructor)
    get edit_course_lesson_path(courses(:algebra), lessons(:draft_lesson))
    assert_response :success
  end

  test "non-owner cannot edit lesson" do
    sign_in users(:other_instructor)
    get edit_course_lesson_path(courses(:algebra), lessons(:intro))
    assert_redirected_to root_path
  end

  test "owner updates allow tutor provider and display mode" do
    sign_in users(:instructor)
    patch course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { title: "Renamed", ai_tutor_provider: "anam", cbai_display_mode: "none" } }
    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro))
    assert_equal "none", lessons(:intro).reload.cbai_display_mode
    assert_equal "anam", lessons(:intro).reload.ai_tutor_provider
    assert_equal "Renamed", lessons(:intro).reload.title
  end

  test "owner can select the horizontal material scroller" do
    sign_in users(:instructor)

    patch course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { material_layout: "scroller" } }

    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro))
    assert_equal "scroller", lessons(:intro).reload.material_layout
  end

  test "show renders material scroller controls when selected" do
    lesson = lessons(:intro)
    lesson.update!(material_layout: "scroller")
    lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "[data-controller='material-scroller']", count: 1
    assert_select "button[data-action='material-scroller#next']", text: /Next/
  end

  test "stacked materials reload the lesson when they unlock the quiz" do
    lesson = lessons(:intro)
    material = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#material-#{material.id}[data-material-completion-reload-on-quiz-unlock-value='true']"
  end

  test "lesson status sits in a frame that material completion can reload on its own" do
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "turbo-frame#lesson-status-frame[target='_top'] #lesson-status"
    assert_select "#lesson-course-sidebar [data-lesson-sidebar-progress='course']"
    assert_select "#lesson-course-sidebar [data-lesson-sidebar-progress='lesson-#{lessons(:intro).id}']"
  end

  test "scroller materials leave the refresh to the scroller" do
    lesson = lessons(:intro)
    lesson.update!(material_layout: "scroller")
    material = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#material-#{material.id}"
    assert_select "#material-#{material.id}[data-material-completion-reload-on-quiz-unlock-value]", count: 0
  end

  test "owner can select the slides lesson layout" do
    sign_in users(:instructor)

    patch course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { lesson_layout: "slides" } }

    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro))
    assert_equal "slides", lessons(:intro).reload.lesson_layout
  end

  test "an empty lesson body leaves the title and media without a placeholder in both layouts" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.cover_image.attach(io: file_fixture("poster.png").open, filename: "cover.png", content_type: "image/png")
    lesson.intro_video.attach(io: file_fixture("clip.mp4").open, filename: "clip.mp4", content_type: "video/mp4")

    Lesson::LESSON_LAYOUTS.each do |layout|
      lesson.update!(lesson_layout: layout, body: "")
      get course_lesson_path(courses(:algebra), lesson)

      assert_response :success
      assert_select "#lesson-introduction" do
        assert_select "h1", text: lesson.title
        assert_select "img"
        assert_select "video source"
        assert_select ".prose, p", count: 0
      end
    end
  end

  test "slides layout shows introduction, each material, quiz and summary as steps" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.update!(lesson_layout: "slides")
    first = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this")
    second = lesson.lesson_materials.create!(title: "Worksheet", kind: :html, body: "Fill this in")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#lesson-slides[data-controller='lesson-slides']", count: 1
    step_ids = css_select("[data-lesson-slides-target='step']").map { |step| step["id"] }
    assert_equal "lesson-step-introduction", step_ids.first
    assert_includes step_ids, "lesson-step-material-#{first.id}"
    assert_includes step_ids, "lesson-step-material-#{second.id}"
    assert_includes step_ids, "lesson-step-quiz"
    assert_operator step_ids.index("lesson-step-material-#{second.id}"), :<, step_ids.index("lesson-step-quiz")
    assert_equal "lesson-step-summary", step_ids.last
    # The URL hash uses step keys that no element has as an id, so loading it never scrolls the page.
    assert_select "#lesson-step-introduction[data-lesson-slides-key='step-introduction']"
    assert_select "#step-introduction", count: 0
    assert_select "[data-lesson-slides-target='dot']", count: step_ids.size
    assert_select "#lesson-step-material-#{first.id} #lesson-materials", count: 1
    assert_select "#lesson-step-summary #lesson-status"
    # The slides drive completion, so materials neither reload the page nor show a separate scroller.
    assert_select "#material-#{first.id}[data-material-completion-reload-on-quiz-unlock-value]", count: 0
    assert_select "[data-controller='material-scroller']", count: 0
    assert_select "#lesson-step-material-#{first.id}[data-lesson-slides-acknowledge-url='#{acknowledge_course_lesson_lesson_material_path(courses(:algebra), lesson, first)}']"
    # Only the first step is reachable until the student moves on.
    assert_select "#lesson-step-introduction[inert]", count: 0
    assert_select "#lesson-step-summary[inert]"
  end

  test "slides layout keeps the material layout setting out of the way" do
    sign_in users(:instructor)
    lessons(:intro).update!(lesson_layout: "slides", material_layout: "scroller")

    get edit_course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "select[name='lesson[lesson_layout]'] option[selected][value='slides']"
    assert_select "[data-lesson-layout-target='pageOnly'].hidden select[name='lesson[material_layout]']"
  end

  test "page layout does not render slides" do
    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-slides", count: 0
    assert_select "#lesson-introduction"
  end

  test "instructor cannot configure a custom tutor script" do
    lesson = lessons(:intro)
    assert_nil lesson.custom_tutor_embed_script
    sign_in users(:instructor)

    patch course_lesson_path(courses(:algebra), lesson), params: {
      lesson: {
        ai_tutor_provider: "custom",
        custom_tutor_embed_type: "script",
        custom_tutor_embed_script: "<script>alert('unsafe')</script>"
      }
    }

    assert_response :unprocessable_entity
    assert_nil lesson.reload.custom_tutor_embed_script
  end

  test "admin can configure a custom tutor script" do
    lesson = lessons(:intro)
    sign_in users(:admin)

    patch course_lesson_path(courses(:algebra), lesson), params: {
      lesson: {
        ai_tutor_provider: "custom",
        custom_tutor_embed_type: "script",
        custom_tutor_embed_script: "<script src=\"https://trusted.example/widget.js\"></script>"
      }
    }

    assert_redirected_to course_lesson_path(courses(:algebra), lesson)
    lesson.reload
    assert_equal "script", lesson.custom_tutor_embed_type
    assert_equal "<script src=\"https://trusted.example/widget.js\"></script>", lesson.custom_tutor_embed_script
  end

  test "show hides ai tutor when display mode is none" do
    lessons(:intro).update!(cbai_display_mode: "none", cbai_token: "tok_intro")

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_no_match "Open AI tutor", response.body
  end

  test "show renders anam avatar tutor when configured" do
    lessons(:intro).update!(
      ai_tutor_provider: "anam",
      anam_api_key: "anam-key",
      anam_persona_id: "persona-123",
      cbai_display_mode: "popup",
      cbai_token: nil
    )

    fake_client = Minitest::Mock.new
    fake_client.expect(:session_token_for_persona, "sess-token", [ "persona-123" ])

    AnamClient.stub(:new, fake_client) do
      get course_lesson_path(courses(:algebra), lessons(:intro))
    end

    fake_client.verify
    assert_response :success
    assert_match "Ask AI tutor", response.body
    assert_select "#anam_launcher_#{lessons(:intro).id}[data-controller='anam-embed']" \
                  "[data-anam-embed-session-token-value='sess-token'][data-anam-embed-display-mode-value='popup']" \
                  "[data-anam-embed-sdk-url-value='#{SiteSetting.current.anam_sdk_url}'][data-anam-embed-hidden-timeout-value='30']"
    # The Anam SDK streams into the video by element id.
    assert_select "video#anam_launcher_#{lessons(:intro).id}_video[data-anam-embed-target='video']"
    assert_select 'button[data-anam-embed-target="muteButton"][disabled]'
    assert_select '[data-anam-embed-target="playButton"]', count: 0
  end

  test "create with cbai api key syncs token from details endpoint" do
    sign_in users(:instructor)
    fake_client = Minitest::Mock.new
    fake_client.expect(:details, { "token" => "tok_from_details", "id" => 4242 })

    CbaiClient.stub(:new, fake_client) do
      post course_lessons_path(courses(:algebra)), params: {
        lesson: {
          title: "Lesson with AI",
          position: 9,
          body: "Body",
          cbai_api_key: "secret-key",
          cbai_display_mode: "popup"
        }
      }
    end

    fake_client.verify
    created = Lesson.order(:id).last
    assert_redirected_to course_lesson_path(courses(:algebra), created)
    assert_equal "secret-key", created.cbai_api_key
    assert_equal "tok_from_details", created.cbai_token
    assert_equal 4242, created.cbai_id
  end

  test "create assigns next position when submitted position is blank" do
    sign_in users(:instructor)

    assert_difference("Lesson.count", 1) do
      post course_lessons_path(courses(:algebra)), params: {
        lesson: {
          title: "Auto-positioned lesson",
          position: "",
          body: "Body"
        }
      }
    end

    created = Lesson.order(:id).last
    assert_redirected_to course_lesson_path(courses(:algebra), created)
    assert_equal 4, created.position
  end

  test "create shows an error when another lesson has the position" do
    sign_in users(:instructor)

    assert_no_difference "Lesson.count" do
      post course_lessons_path(courses(:algebra)), params: {
        lesson: { title: "Duplicate position", position: lessons(:intro).position }
      }
    end

    assert_response :unprocessable_entity
    assert_select "li", text: "Position has already been taken"
  end

  test "update rejects a duplicate position and preserves the saved order" do
    sign_in users(:instructor)
    lesson = lessons(:advanced)

    patch course_lesson_path(courses(:algebra), lesson), params: {
      lesson: { position: lessons(:intro).position }
    }

    assert_response :unprocessable_entity
    assert_select "li", text: "Position has already been taken"
    assert_equal 2, lesson.reload.position
  end

  test "edit form masks saved ChatBar and Anam keys" do
    lessons(:intro).update!(cbai_api_key: "saved-cbai-secret", anam_api_key: "saved-anam-secret")
    sign_in users(:instructor)

    CbaiClient.stub(:new, Struct.new(:details).new({ "business_name" => "Algebra tutor" })) do
      get edit_course_lesson_path(courses(:algebra), lessons(:intro))
    end

    assert_response :success
    assert_select 'input[name="lesson[cbai_api_key]"][type="password"][placeholder=?]', "Key saved — leave blank to keep it"
    assert_select 'input[name="lesson[anam_api_key]"][type="password"][placeholder=?]', "Key saved — leave blank to keep it"
    assert_select "[data-chatbar-name]", text: "Algebra tutor"
    assert_not_includes response.body, "saved-cbai-secret"
    assert_not_includes response.body, "saved-anam-secret"
  end

  test "edit form offers to remove saved keys only when a key is saved" do
    lessons(:intro).update!(cbai_api_key: "saved-cbai-secret", anam_api_key: nil)
    sign_in users(:instructor)

    CbaiClient.stub(:new, Struct.new(:details).new({ "business_name" => "Algebra tutor" })) do
      get edit_course_lesson_path(courses(:algebra), lessons(:intro))
    end

    assert_select 'input[type="checkbox"][name="lesson[remove_cbai_api_key]"]'
    assert_select 'input[type="checkbox"][name="lesson[remove_anam_api_key]"]', count: 0
  end

  test "edit form shows the ChatBar AI key outside the tutor provider fields, whatever the tutor" do
    lessons(:intro).update!(ai_tutor_provider: "anam", cbai_api_key: "saved-cbai-secret")
    sign_in users(:instructor)

    CbaiClient.stub(:new, Struct.new(:details).new({ "business_name" => "Algebra tutor" })) do
      get edit_course_lesson_path(courses(:algebra), lessons(:intro))
    end

    assert_response :success
    assert_select "fieldset#chatbar-ai-key" do
      assert_select 'input[name="lesson[cbai_api_key]"][type="password"]'
      assert_select '[data-chatbar-name-target="name"]', text: /Algebra tutor/
      assert_select 'input[type="checkbox"][name="lesson[remove_cbai_api_key]"]'
      assert_select "#chatbar-ai-key-hint", text: /AI marking/
    end
    assert_select '[data-ai-tutor-provider-target] input[name="lesson[cbai_api_key]"]', count: 0
  end

  test "edit remains available when ChatBar name lookup fails" do
    lessons(:intro).update!(cbai_api_key: "saved-key")
    sign_in users(:instructor)

    CbaiClient.stub(:new, ->(**) { raise CbaiClient::Error, "unavailable" }) do
      get edit_course_lesson_path(courses(:algebra), lessons(:intro))
    end

    assert_response :success
    assert_select "[data-chatbar-name]", text: "Name unavailable"
    assert_not_includes response.body, "saved-key"
  end

  test "edit without a ChatBar key does not look up a name" do
    lessons(:intro).update!(cbai_api_key: nil)
    sign_in users(:instructor)

    CbaiClient.stub(:new, ->(**) { flunk "should not contact ChatBar without a key" }) do
      get edit_course_lesson_path(courses(:algebra), lessons(:intro))
    end

    assert_response :success
    assert_select "[data-chatbar-name]", text: "No ChatBar connected"
  end

  test "instructor can remove the saved ChatBar key to turn off AI marking" do
    lessons(:intro).update!(cbai_api_key: "saved-cbai-secret")
    sign_in users(:instructor)

    patch course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { ai_tutor_provider: "none", cbai_api_key: "", remove_cbai_api_key: "1" } }

    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro))
    assert_nil lessons(:intro).reload.cbai_api_key
  end

  test "create with invalid cbai api key shows an error" do
    sign_in users(:instructor)

    CbaiClient.stub(:new, ->(*) { raise CbaiClient::Error, "unauthorized" }) do
      assert_no_difference("Lesson.count") do
        post course_lessons_path(courses(:algebra)), params: {
          lesson: {
            title: "Broken AI lesson",
            position: 9,
            body: "Body",
            cbai_api_key: "bad-key"
          }
        }
      end
    end

    assert_response :unprocessable_entity
    assert_match "could not load ChatBar AI details: unauthorized", response.body
  end

  test "lesson_params does not permit video_url" do
    sign_in users(:instructor)
    patch course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { title: "T", video_url: "https://example.com/x.mp4" } }
    assert_nil lessons(:intro).reload.video_url
  end

  test "update saves rich text body with links" do
    sign_in users(:instructor)
    html_body = '<p>Read the <a href="https://ruby-lang.org">Ruby docs</a>.</p>'

    patch course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { body: html_body } }

    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro))
    assert_includes lessons(:intro).reload.body.to_s, 'href="https://ruby-lang.org"'

    get course_lesson_path(courses(:algebra), lessons(:intro))
    assert_response :success
    assert_match 'href="https://ruby-lang.org"', response.body
    assert_match "Ruby docs", response.body
  end

  test "video_youtube_update saves URL and purges any uploaded video" do
    sign_in users(:instructor)
    lessons(:intro).intro_video.attach(io: StringIO.new("x"), filename: "x.mp4", content_type: "video/mp4")
    patch video_youtube_course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { video_url: "https://www.youtube.com/watch?v=abc" } }
    assert_redirected_to edit_course_lesson_path(courses(:algebra), lessons(:intro))
    lessons(:intro).reload
    assert_equal "https://www.youtube.com/watch?v=abc", lessons(:intro).video_url
    assert_not lessons(:intro).intro_video.attached?
  end

  test "video_synthesia stores api key and lists videos" do
    sign_in users(:instructor)

    fake_client = Minitest::Mock.new
    fake_client.expect(:videos, [
      {
        "id" => "vid-123",
        "title" => "Welcome",
        "status" => "complete",
        "download" => "https://downloads.example.com/welcome.mp4"
      }
    ])

    SynthesiaClient.stub(:new, fake_client) do
      get video_synthesia_course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { fetch: "1", lesson: { synthesia_api_key: "syn-key" } }
    end

    fake_client.verify
    assert_response :success
    assert_equal "syn-key", lessons(:intro).reload.synthesia_api_key
    assert_match "Available Synthesia videos", response.body
    assert_match "Welcome", response.body
  end

  test "import_synthesia_video attaches downloaded file and clears video_url" do
    sign_in users(:instructor)
    lessons(:intro).update!(synthesia_api_key: "syn-key", video_url: "https://example.com/old.mp4")

    fake_client = Minitest::Mock.new
    video = {
      "id" => "vid-123",
      "title" => "Synthesia welcome",
      "status" => "complete",
      "download" => "https://downloads.example.com/welcome.mp4"
    }
    fake_client.expect(:video, video, [ "vid-123" ])
    fake_client.expect(:download_video, nil) do |payload, &block|
      block.call(StringIO.new("video-data"), filename: "synthesia-welcome.mp4", content_type: "video/mp4")
      payload == video
    end

    SynthesiaClient.stub(:new, fake_client) do
      post import_synthesia_video_course_lesson_path(courses(:algebra), lessons(:intro), video_id: "vid-123")
    end

    fake_client.verify
    assert_redirected_to edit_course_lesson_path(courses(:algebra), lessons(:intro))
    lessons(:intro).reload
    assert_nil lessons(:intro).video_url
    assert lessons(:intro).intro_video.attached?
    assert_equal "synthesia-welcome.mp4", lessons(:intro).intro_video.filename.to_s
  end

  test "video_heygen stores api key and fetches a video by id" do
    sign_in users(:instructor)

    fake_client = Minitest::Mock.new
    fake_client.expect(:video, {
      "id" => "vid_abc123",
      "title" => "HeyGen welcome",
      "status" => "completed",
      "video_url" => "https://files.heygen.com/video/vid_abc123.mp4"
    }, [ "vid_abc123" ])

    HeygenClient.stub(:new, fake_client) do
      get video_heygen_course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { fetch: "1", video_id: "vid_abc123", lesson: { heygen_api_key: "hey-key" } }
    end

    fake_client.verify
    assert_response :success
    assert_equal "hey-key", lessons(:intro).reload.heygen_api_key
    assert_match "HeyGen welcome", response.body
  end

  test "import_heygen_video attaches downloaded file and clears video_url" do
    sign_in users(:instructor)
    lessons(:intro).update!(heygen_api_key: "hey-key", video_url: "https://example.com/old.mp4")

    fake_client = Minitest::Mock.new
    video = {
      "id" => "vid_abc123",
      "title" => "HeyGen welcome",
      "status" => "completed",
      "video_url" => "https://files.heygen.com/video/vid_abc123.mp4"
    }
    fake_client.expect(:video, video, [ "vid_abc123" ])
    fake_client.expect(:download_video, nil) do |payload, &block|
      block.call(StringIO.new("video-data"), filename: "heygen-welcome.mp4", content_type: "video/mp4")
      payload == video
    end

    HeygenClient.stub(:new, fake_client) do
      post import_heygen_video_course_lesson_path(courses(:algebra), lessons(:intro), video_id: "vid_abc123")
    end

    fake_client.verify
    assert_redirected_to edit_course_lesson_path(courses(:algebra), lessons(:intro))
    lessons(:intro).reload
    assert_nil lessons(:intro).video_url
    assert lessons(:intro).intro_video.attached?
    assert_equal "heygen-welcome.mp4", lessons(:intro).intro_video.filename.to_s
  end

  test "destroy_video clears url and attachment" do
    sign_in users(:instructor)
    lessons(:intro).update!(video_url: "https://example.com/x.mp4")
    delete destroy_video_course_lesson_path(courses(:algebra), lessons(:intro))
    assert_redirected_to edit_course_lesson_path(courses(:algebra), lessons(:intro))
    assert_nil lessons(:intro).reload.video_url
  end

  test "poster_update attaches image and destroy_poster removes it" do
    sign_in users(:instructor)
    image = fixture_file_upload("poster.png", "image/png")
    patch poster_course_lesson_path(courses(:algebra), lessons(:intro)),
          params: { lesson: { poster_image: image } }
    assert lessons(:intro).reload.poster_image.attached?
    delete destroy_poster_course_lesson_path(courses(:algebra), lessons(:intro))
    assert_not lessons(:intro).reload.poster_image.attached?
  end

  test "publish and unpublish work for owner" do
    sign_in users(:instructor)
    post publish_course_lesson_path(courses(:algebra), lessons(:draft_lesson))
    assert lessons(:draft_lesson).reload.published?
    post unpublish_course_lesson_path(courses(:algebra), lessons(:draft_lesson))
    assert_not lessons(:draft_lesson).reload.published?
  end

  test "a lesson publish that fails to save says so and leaves the lesson a draft" do
    lesson = lessons(:draft_lesson)
    lesson.update_column(:title, "")
    sign_in users(:instructor)
    post publish_course_lesson_path(courses(:algebra), lesson, return_to: "admin_lessons")
    assert_redirected_to admin_course_lessons_path(courses(:algebra))
    assert_nil flash[:notice]
    assert_match "Title can't be blank", flash[:alert]
    assert_not lesson.reload.published?
  end

  test "a lesson unpublish that fails to save says so and leaves the lesson live" do
    lesson = lessons(:intro)
    lesson.update_column(:title, "")
    sign_in users(:instructor)
    post unpublish_course_lesson_path(courses(:algebra), lesson)
    assert_nil flash[:notice]
    assert_match "Title can't be blank", flash[:alert]
    assert lesson.reload.published?
  end

  test "final lesson quiz dialog announces course completion and certificate availability" do
    enrollment = enrollments(:student_in_algebra)
    enrollment.progresses.create!(lesson: lessons(:advanced), status: :completed)
    sign_in users(:student)

    answers = lessons(:intro).questions.to_h { |question| [ question.id.to_s, question.correct_answer ] }
    post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)), params: { answers: answers }

    assert enrollment.reload.fully_completed?
    assert_equal courses(:algebra).id, flash[:popup_certificate_course_id]
    assert_includes flash[:popup], "Lesson marked complete."
    follow_redirect!
    assert_response :success
    assert_select "#lesson-status a[href=?]", course_certificate_path(courses(:algebra), format: :pdf)
    assert_select "[role=dialog] #dialog-completion-summary" do
      assert_select "p", text: "Certificate available"
      assert_select "a[href=?]", course_certificate_path(courses(:algebra))
      assert_select "a[href=?]", course_certificate_path(courses(:algebra), format: :pdf)
    end
  end

  test "passing a lesson while the course is incomplete does not announce a certificate" do
    sign_in users(:student)
    answers = lessons(:intro).questions.to_h { |question| [ question.id.to_s, question.correct_answer ] }
    post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)), params: { answers: answers }

    assert_includes flash[:popup], "Lesson marked complete."
    assert_nil flash[:popup_certificate_course_id]
    assert_not enrollments(:student_in_algebra).reload.fully_completed?
  end

  test "submit_quiz scores answers and updates progress" do
    sign_in users(:student)
    post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)),
         params: { answers: { questions(:intro_q1).id.to_s => "2", questions(:intro_q2).id.to_s => "wrong" } }
    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro), anchor: "lesson-status")
    enrollment = enrollments(:student_in_algebra)
    # Answers persisted
    qa1 = QuestionAnswer.find_by!(enrollment: enrollment, question: questions(:intro_q1))
    qa2 = QuestionAnswer.find_by!(enrollment: enrollment, question: questions(:intro_q2))
    assert_equal "2", qa1.answer_text
    assert_equal "wrong", qa2.answer_text
    # Score: 1 correct out of 2 equal-weighted MC questions = 50%
    progress = Progress.find_by!(enrollment: enrollment, lesson: lessons(:intro))
    assert_equal 50.0, progress.score.to_f
    assert progress.in_progress?
    assert_nil flash[:popup_certificate_course_id]
    assert_equal 1, progress.quiz_attempts.count
    assert_equal 50.0, progress.quiz_attempts.ordered.last.score.to_f
  end

  test "show displays latest marked quiz results for enrolled student" do
    sign_in users(:student)
    questions(:intro_q2).tap do |question|
      question.correct_answer = "matrix-only-answer"
      question.choices_list = [ "matrix-only-answer", "wrong" ]
      question.save!
    end

    post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)),
         params: { answers: { questions(:intro_q1).id.to_s => "2", questions(:intro_q2).id.to_s => "wrong" } }

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#quiz-results h2", text: "Quiz answer feedback"
    assert_match 'id="quiz-results"', response.body
    assert_match 'data-controller="collapsible"', response.body
    assert_match 'data-expanded="false"', response.body
    assert_match 'data-collapsible-target="content"', response.body
    assert_match 'class="space-y-3 mt-4 hidden"', response.body
    assert_no_match "Question 1", response.body
    assert_no_match "Question 2", response.body
    assert_match "What is 1 + 1?", response.body
    assert_match "Correct", response.body
    assert_match "What is 2 + 2?", response.body
    assert_match "Incorrect", response.body
    assert_match "wrong", response.body
    assert_match "Correct answer", response.body
    assert_select "#quiz-results" do |elements|
      assert_no_match "matrix-only-answer", elements.first.to_html
    end
  end

  test "submit_quiz stores score for each attempt" do
    sign_in users(:student)

    post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)),
         params: { answers: { questions(:intro_q1).id.to_s => "2", questions(:intro_q2).id.to_s => "wrong" } }
    post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)),
         params: { answers: { questions(:intro_q1).id.to_s => "2", questions(:intro_q2).id.to_s => "4" } }

    progress = Progress.find_by!(enrollment: enrollments(:student_in_algebra), lesson: lessons(:intro))
    attempts = progress.quiz_attempts.ordered.to_a

    assert_equal 2, attempts.size
    assert_equal [ 1, 2 ], attempts.map(&:attempt_number)
    assert_equal [ 50.0, 100.0 ], attempts.map { |a| a.score.to_f }
  end

  test "student cannot submit quiz answers for an unpublished lesson" do
    sign_in users(:student)

    assert_no_difference("QuestionAnswer.count") do
      post submit_quiz_course_lesson_path(courses(:algebra), lessons(:draft_lesson)),
           params: { answers: {} }
    end

    assert_redirected_to root_path
  end

  test "submit_quiz enqueues LessonScoringJob when lesson has free-text questions and a CBAI key" do
    sign_in users(:student)
    lessons(:intro).update!(cbai_api_key: "test-key")
    questions(:intro_q1).update!(kind: :free_text)

    freeze_time do
      assert_enqueued_with(job: LessonScoringJob) do
        post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)),
             params: { answers: { questions(:intro_q1).id.to_s => "my answer", questions(:intro_q2).id.to_s => "4" } }
      end

      assert_enqueued_with(job: ScoringCleanupJob, at: 10.minutes.from_now)
    end

    assert_enqueued_jobs 2, only: [ LessonScoringJob, ScoringCleanupJob ]

    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro), anchor: "lesson-status")
    assert_match "AI", flash[:popup]

    progress = Progress.find_by!(enrollment: enrollments(:student_in_algebra), lesson: lessons(:intro))
    assert_nil progress.score
    attempt = progress.quiz_attempts.ordered.last
    assert_not_nil attempt
    assert attempt.pending?
    assert_nil attempt.score
  end

  test "refreshing an overdue submission cannot assign zero or bypass retries" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.update!(cbai_api_key: "test-key")
    questions(:intro_q1).update!(kind: :free_text)
    post submit_quiz_course_lesson_path(lesson.course, lesson), params: { answers: { questions(:intro_q1).id => "Two" } }
    progress = progresses(:student_intro)
    progress.update!(scoring_submitted_at: 6.minutes.ago)

    get course_lesson_path(lesson.course, lesson)
    assert_response :success
    assert_nil progress.reload.score
    assert progress.quiz_attempts.sole.pending?
    assert_nil progress.pending_answers.sole.ai_score
  end

  test "submit_quiz settles an overdue AI attempt instead of blocking the student" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.update!(cbai_api_key: "test-key")
    questions(:intro_q1).update!(kind: :free_text)
    progress = progresses(:student_intro)
    QuestionAnswer.create!(enrollment: enrollments(:student_in_algebra), question: questions(:intro_q1),
                           answer_text: "Two", ai_score: 9, scored_at: 1.hour.ago)
    stuck = progress.quiz_attempts.create!(enrollment: enrollments(:student_in_algebra), lesson: lesson, attempt_number: 1,
                                           status: :pending, submitted_at: (ScoringCleanupJob::OVERDUE_AFTER + 1.minute).ago)

    post submit_quiz_course_lesson_path(lesson.course, lesson),
         params: { answers: { questions(:intro_q1).id.to_s => "Two", questions(:intro_q2).id.to_s => "4" } }

    assert_not_equal I18n.t("marking.already_pending"), flash[:alert]
    assert stuck.reload.scored?
    assert_equal 2, progress.quiz_attempts.count
  end

  test "lesson page hands overdue AI answers to a human marker" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.update!(cbai_api_key: "test-key")
    questions(:intro_q1).update!(kind: :free_text)
    progress = progresses(:student_intro)
    answer = QuestionAnswer.create!(enrollment: enrollments(:student_in_algebra), question: questions(:intro_q1), answer_text: "Two")
    progress.quiz_attempts.create!(enrollment: enrollments(:student_in_algebra), lesson: lesson, attempt_number: 1,
                                   status: :pending, submitted_at: (ScoringCleanupJob::OVERDUE_AFTER + 1.minute).ago)

    get course_lesson_path(lesson.course, lesson)

    assert_response :success
    assert answer.reload.manual_review?
    assert_match I18n.t("lessons.show.awaiting_manual_marking"), response.body
  end

  test "submit_quiz with free-text and no CBAI key saves pending answers without scoring" do
    sign_in users(:student)
    lessons(:intro).update!(cbai_api_key: nil)
    questions(:intro_q1).update!(kind: :free_text)

    assert_no_enqueued_jobs(only: LessonScoringJob) do
      post submit_quiz_course_lesson_path(courses(:algebra), lessons(:intro)),
           params: { answers: { questions(:intro_q1).id.to_s => "my answer", questions(:intro_q2).id.to_s => "4" } }
    end

    assert_redirected_to course_lesson_path(courses(:algebra), lessons(:intro), anchor: "lesson-status")
    assert_match "instructor will be notified", flash[:popup_alert]
    assert_nil flash[:popup]

    progress = Progress.find_by!(enrollment: enrollments(:student_in_algebra), lesson: lessons(:intro))
    assert_nil progress.score
    assert progress.in_progress?

    attempt = progress.quiz_attempts.ordered.last
    assert_not_nil attempt
    assert attempt.pending?
    assert_nil attempt.score
  end

  test "owner viewing a manual-marking lesson is told why AI marking is off" do
    lessons(:intro).update!(cbai_api_key: nil)
    questions(:intro_q1).update!(kind: :free_text)
    enrollment = Enrollment.create!(user: users(:instructor), course: courses(:algebra), role: 0, enrolled_at: Time.current)
    QuestionAnswer.create!(enrollment: enrollment, question: questions(:intro_q1), answer_text: "my answer")
    sign_in users(:instructor)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#manual-marking-reason", text: /no ChatBar AI API key/
    assert_select "#manual-marking-reason a[href=?]", edit_course_lesson_path(courses(:algebra), lessons(:intro), anchor: "chatbar-ai-key")
  end

  test "student sees awaiting manual marking without the staff hint" do
    lessons(:intro).update!(cbai_api_key: nil)
    questions(:intro_q1).update!(kind: :free_text)
    QuestionAnswer.create!(enrollment: enrollments(:student_in_algebra), question: questions(:intro_q1), answer_text: "my answer")
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_includes response.body, "Awaiting manual marking"
    assert_select "#manual-marking-reason", count: 0
  end

  test "lesson sidebar thumbnails keep the 728x320 upload shape" do
    lessons(:intro).cover_image.attach(io: file_fixture("poster.png").open, filename: "cover.png", content_type: "image/png")

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-course-sidebar img[class~=?]", "aspect-[728/320]"
    assert_select "#lesson-course-sidebar img[class~=h-28]", count: 0
  end

  test "owner deletes a lesson with learner history and returns to the course" do
    course = courses(:algebra)
    lesson = lessons(:intro)
    enrollment = enrollments(:student_in_algebra)
    progress = enrollment.progresses.find_or_create_by!(lesson: lesson)
    QuizAttempt.create!(progress: progress, enrollment: enrollment, lesson: lesson, attempt_number: 1, score: 50, submitted_at: Time.current)

    sign_in users(:instructor)
    assert_difference -> { Lesson.count } => -1, -> { QuizAttempt.where(lesson_id: lesson.id).count } => -1 do
      delete course_lesson_path(course, lesson)
    end

    assert_redirected_to course_path(course)
    assert_response :see_other
    assert_equal "Lesson deleted.", flash[:notice]
    assert_not Progress.exists?(lesson_id: lesson.id)
    assert_not Rating.exists?(lesson_id: lesson.id)
    assert_not Question.exists?(lesson_id: lesson.id)
  end

  test "another instructor cannot delete a lesson they do not own" do
    sign_in users(:other_instructor)
    assert_no_difference -> { Lesson.count } do
      delete course_lesson_path(courses(:algebra), lessons(:intro))
    end
    assert_redirected_to root_path
  end

  test "edit page shows a Delete button with confirmation for the owner" do
    course = courses(:algebra)
    lesson = lessons(:intro)
    sign_in users(:instructor)

    get edit_course_lesson_path(course, lesson)

    assert_response :success
    assert_select "#lesson-danger-zone h2", text: "Danger zone"
    assert_select "#delete-lesson-dialog input[name=return_to]", 0
    assert_select "#lesson-danger-zone button[data-status-modal-dialog-id-value=delete-lesson-dialog]", text: "Delete lesson"
    assert_select "#delete-lesson-dialog" do
      assert_select "h3", text: "Delete this lesson?"
      assert_select "[data-delete-dialog-body]", text: /all student progress and answers for it. This cannot be undone/
      assert_select "form[action=?] input[name=_method][value=delete]", course_lesson_path(course, lesson)
    end
  end

  test "admin deletes a lesson from its edit page and returns to the admin course page" do
    course = courses(:algebra)
    lesson = lessons(:advanced)
    sign_in users(:admin)

    get edit_admin_course_path(course)
    assert_select "a[href=?]", edit_course_lesson_path(course, lesson)
    assert_select "form[action=?] input[name=_method][value=delete]", course_lesson_path(course, lesson), count: 0

    get edit_course_lesson_path(course, lesson)
    assert_select "#delete-lesson-dialog form[action=?] input[name=return_to][value=admin]", course_lesson_path(course, lesson)

    assert_difference -> { Lesson.count }, -1 do
      delete course_lesson_path(course, lesson, return_to: "admin")
    end
    assert_redirected_to edit_admin_course_path(course)
  end

  test "publish, unpublish and delete return to the admin lessons index when asked" do
    course = courses(:algebra)
    sign_in users(:admin)

    post publish_course_lesson_path(course, lessons(:draft_lesson)), params: { return_to: "admin_lessons" }
    assert_redirected_to admin_course_lessons_path(course)

    post unpublish_course_lesson_path(course, lessons(:draft_lesson)), params: { return_to: "admin_lessons" }
    assert_redirected_to admin_course_lessons_path(course)

    delete course_lesson_path(course, lessons(:draft_lesson)), params: { return_to: "admin_lessons" }
    assert_redirected_to admin_course_lessons_path(course)
  end

  test "unknown return_to falls back to the default redirect" do
    course = courses(:algebra)
    sign_in users(:instructor)
    post publish_course_lesson_path(course, lessons(:draft_lesson)), params: { return_to: "https://evil.example" }
    assert_redirected_to course_lesson_path(course, lessons(:draft_lesson))
  end

  test "show links to the previous and next lessons for a student who is not enrolled" do
    enrollments(:student_in_algebra).destroy!
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "nav[aria-label=?]", "Lesson navigation" do
      assert_select "a[rel=next][href=?]", course_lesson_path(courses(:algebra), lessons(:advanced)), text: /Quadratic equations/
      assert_select "a[rel=prev]", count: 0
    end

    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_select "nav[aria-label=?] a[rel=prev][href=?]", "Lesson navigation", course_lesson_path(courses(:algebra), lessons(:intro))
  end

  test "show marks a locked next lesson with a padlock that opens the locked dialog" do
    courses(:algebra).update!(sequential_lessons: true)
    sign_in users(:student)

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "nav[aria-label=?] a[rel=next][aria-controls=?]", "Lesson navigation", "locked-dialog" do
      assert_select "span.cb-icon[role=img][aria-label=?]", I18n.t("locked.label")
    end
  end

  test "show gives editors previous and next links through draft lessons" do
    sign_in users(:instructor)

    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav[aria-label=?] a[rel=next][href=?]", "Lesson navigation", course_lesson_path(courses(:algebra), lessons(:draft_lesson))
    assert_select "nav[aria-label=?] a[rel=next][aria-controls]", "Lesson navigation", count: 0
  end

  test "slides layout puts the previous and next lessons at the ends of the deck" do
    sign_in users(:student)
    lessons(:advanced).update!(lesson_layout: "slides")

    get course_lesson_path(courses(:algebra), lessons(:advanced))

    assert_response :success
    assert_select "nav[aria-label=?]", "Lesson navigation", count: 0
    # On the first step the previous lesson replaces the Previous button.
    assert_select "#lesson-slides a[rel=prev][data-lesson-slides-target='previousLesson'][href=?]", course_lesson_path(courses(:algebra), lessons(:intro)), text: /Intro to Algebra/
    assert_select "#lesson-slides a[rel=prev][hidden]", count: 0
    assert_select "#lesson-slides button[data-lesson-slides-target='previous'][hidden]"
  end

  test "slides layout keeps a locked next lesson behind the padlock and locked dialog" do
    courses(:algebra).update!(sequential_lessons: true)
    sign_in users(:student)
    lessons(:intro).update!(lesson_layout: "slides")

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "nav[aria-label=?]", "Lesson navigation", count: 0
    assert_select "#lesson-slides a[rel=next][data-lesson-slides-target='nextLesson'][hidden][aria-controls=?]", "locked-dialog" do
      assert_select "span.cb-icon[role=img][aria-label=?]", I18n.t("locked.label")
    end
    assert_select "#lesson-slides a[rel=prev]", count: 0
    assert_select "#lesson-slides button[data-lesson-slides-target='next']:not([hidden])"
  end

  test "slides layout puts the enrol prompt beside the AI tutor above the steps" do
    enrollments(:student_in_algebra).destroy!
    sign_in users(:student)
    lessons(:intro).update!(lesson_layout: "slides")

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-slides-header", count: 1 do
      assert_select "#cbai_launcher_#{lessons(:intro).id}"
      assert_select "form[action=?] button", course_enrollments_path(courses(:algebra)), text: /#{I18n.t("lessons.show.enrol_now")}/
    end
    # Once in the header, once as the closing step.
    assert_select "form[action=?]", course_enrollments_path(courses(:algebra)), count: 2
    assert_operator response.body.index("lesson-slides-header"), :<, response.body.index('id="lesson-slides"')
  end

  test "slides layout header holds only the tutor once the student is enrolled" do
    sign_in users(:student)
    lessons(:intro).update!(lesson_layout: "slides")

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-slides-header #cbai_launcher_#{lessons(:intro).id}"
    assert_select "form[action=?]", course_enrollments_path(courses(:algebra)), count: 0
  end

  test "slides layout sizes video materials to fill their step" do
    lesson = lessons(:intro)
    lesson.update!(lesson_layout: "slides")
    video = lesson.lesson_materials.create!(title: "Watch", kind: :video_url, url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    reading = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#lesson-step-material-#{video.id}.slide-fit-step .slide-fit-media > .slide-fit-frame iframe"
    assert_select "#lesson-step-material-#{reading.id}.slide-fit-step", count: 0

    lesson.update!(lesson_layout: "page")
    get course_lesson_path(courses(:algebra), lesson)

    assert_select "#material-#{video.id} iframe"
    assert_select ".slide-fit-media", count: 0
  end

  test "slides layout shows materials without collapse toggles" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.update!(lesson_layout: "slides")
    material = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#material-#{material.id}[data-controller='material-completion']"
    assert_select "#material-#{material.id} [data-action*='collapsible#toggle']", count: 0
    assert_select "#material-#{material.id} [data-collapsible-target]", count: 0
    assert_select "#material-#{material.id} .material-body", text: /Read this/

    lesson.update!(lesson_layout: "page")
    get course_lesson_path(courses(:algebra), lesson)

    assert_select "#material-#{material.id}[data-controller='collapsible material-completion']"
    assert_select "#material-#{material.id} button[data-action='click->collapsible#toggle']"
  end

  test "slides layout closes with an enrol step instead of an empty summary" do
    enrollments(:student_in_algebra).destroy!
    sign_in users(:student)
    lessons(:intro).update!(lesson_layout: "slides")
    # Development wraps every partial in BEGIN / END comments; they must not count as content.
    previous = ActionView::Base.annotate_rendered_view_with_filenames
    ActionView::Base.annotate_rendered_view_with_filenames = true

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    step_ids = css_select("[data-lesson-slides-target='step']").map { |step| step["id"] }
    assert_equal "lesson-step-enrol", step_ids.last
    assert_select "#lesson-step-summary", count: 0
    assert_select "#lesson-step-enrol form[action=?] button", course_enrollments_path(courses(:algebra)), text: /#{I18n.t("lessons.show.enrol_now")}/
  ensure
    ActionView::Base.annotate_rendered_view_with_filenames = previous
  end

  test "slides layout has no closing step for editors who are not enrolled" do
    sign_in users(:instructor)
    lessons(:intro).update!(lesson_layout: "slides")

    get course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "#lesson-step-summary", count: 0
    assert_select "#lesson-step-enrol", count: 0
  end

  test "slides layout leaves the one-at-a-time quiz arrows to the deck" do
    sign_in users(:student)
    lesson = lessons(:intro)
    lesson.update!(lesson_layout: "slides", quiz_layout: "one_at_a_time")

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#lesson-step-quiz [data-controller~='quiz-single']"
    assert_select "#lesson-step-quiz [data-quiz-single-target='nextBtn']", count: 0
    assert_select "#lesson-step-quiz [data-quiz-single-target='prevBtn']", count: 0
    assert_select "#lesson-slides[data-action*='quiz-single:changed->lesson-slides#quizChanged']"

    lesson.update!(lesson_layout: "page")
    get course_lesson_path(courses(:algebra), lesson)

    assert_select "[data-quiz-single-target='nextBtn']", count: 1
  end

  test "a course lesson layout decides how its lessons are shown and locks the lesson setting" do
    lessons(:intro).update!(lesson_layout: "page")
    courses(:algebra).update!(lesson_layout: "slides")

    get course_lesson_path(courses(:algebra), lessons(:intro))
    assert_select "#lesson-slides"

    sign_in users(:instructor)
    get edit_course_lesson_path(courses(:algebra), lessons(:intro))

    assert_response :success
    assert_select "select[name='lesson[lesson_layout]'][disabled] option[selected][value='slides']"
    assert_select "a[href=?]", edit_course_path(courses(:algebra)), text: /Change it in the/
    assert_select "[data-lesson-layout-target='pageOnly'].hidden"

    # The disabled field is not submitted, so saving the lesson keeps its own layout.
    patch course_lesson_path(courses(:algebra), lessons(:intro)), params: { lesson: { title: "Renamed" } }
    assert_equal "page", lessons(:intro).reload.lesson_layout
  end

  test "slides layout fits a ChatBar session shown as a video, but not a text-only one" do
    lesson = lessons(:intro)
    lesson.update!(lesson_layout: "slides")
    attrs = { kind: :chatbar, chatbar_token: "tok", chatbar_prompt: "Coach me", body: "Start your session." }
    video = lesson.lesson_materials.new(attrs.merge(title: "Coach"))
    video.poster_image.attach(fixture_file_upload("poster.png", "image/png"))
    video.save!
    columns = lesson.lesson_materials.new(attrs.merge(title: "Side by side", chatbar_layout: "columns"))
    columns.poster_image.attach(fixture_file_upload("poster.png", "image/png"))
    columns.save!
    text = lesson.lesson_materials.create!(attrs.merge(title: "Text chat"))

    get course_lesson_path(courses(:algebra), lesson)

    assert_response :success
    assert_select "#lesson-step-material-#{video.id}.slide-fit-step .slide-fit-panel .slide-fit-media .slide-fit-frame"
    assert_select "#lesson-step-material-#{video.id} .slide-fit-mount[data-chatbar-material-target='mount']"
    assert_select "#lesson-step-material-#{columns.id}.slide-fit-step", count: 0
    assert_select "#lesson-step-material-#{text.id}.slide-fit-step", count: 0
  end
end
