require "test_helper"

class SubjectsControllerTest < ActionDispatch::IntegrationTest
  test "index is accessible anonymously" do
    get subjects_path
    assert_response :success
  end

  test "index shows the collapsible structure guide above the subjects" do
    get subjects_path

    assert_response :success
    assert_select "#subjects-guide h2", text: "How everything is organised"
    assert_select "#subjects-guide button[aria-controls=?][aria-expanded=?]", "subjects-guide-content", "true"
    assert_select "#subjects-guide-content ol > li", count: 4
    assert_select "#subjects-guide-content p", text: "For example: Mathematics"
    assert_match "Subject → Course → Lesson.", response.body
  end

  test "index renders the guide hidden when the learner hid it before" do
    cookies["subjects_guide_expanded_guest"] = "false"

    get subjects_path

    assert_response :success
    assert_select "#subjects-guide[data-expanded=?]", "false"
    assert_select "#subjects-guide button[aria-expanded=?]", "false"
    assert_select "#subjects-guide-content.hidden"
  end

  test "index keeps the hide choice per signed in user" do
    student = users(:student)
    cookies["subjects_guide_expanded_guest"] = "false"
    sign_in student

    get subjects_path

    assert_response :success
    assert_select "#subjects-guide[data-collapsible-cookie-name-value=?]", "subjects_guide_expanded_#{student.id}"
    assert_select "#subjects-guide button[aria-expanded=?]", "true"
    assert_select "#subjects-guide-content.hidden", count: 0
  end

  test "index guide uses the configured terminology" do
    setting = SiteSetting.current
    original_terminology = setting.terminology.deep_dup
    setting.update!(terminology: { "en" => { "course_one" => "Module", "course_other" => "Modules" } })

    get subjects_path

    assert_response :success
    assert_select "#subjects-guide-content ol > li span", text: "Module"
    assert_select "#subjects-guide-content ol > li span", text: "Several per module"
    assert_match "Subject → Module → Lesson.", response.body
  ensure
    setting.update!(terminology: original_terminology)
    TerminologyApplier.call
  end

  test "index guide is translated for German learners" do
    student = users(:student)
    student.update!(locale: "de")
    sign_in student

    get subjects_path

    assert_response :success
    assert_select "#subjects-guide h2", text: "So ist alles aufgebaut"
    assert_select "#subjects-guide button span", text: "Anleitung ausblenden"
    assert_match "Fach → Kurs → Lektion.", response.body
  end

  test "show by slug works" do
    get subject_path(subjects(:math))
    assert_response :success
    assert_match(/Algebra/, response.body)
  end

  test "show only lists published courses" do
    get subject_path(subjects(:math))
    assert_no_match(/Draft Course/, response.body)
  end

  test "show filters courses by signed in user's course languages" do
    courses(:algebra).update!(locale: "en")
    student = users(:student)
    student.update!(course_locales: [ "de" ])
    sign_in student

    get subject_path(subjects(:math))

    assert_response :success
    assert_no_match(/Algebra/, response.body)
  end

  test "show course card images keep the 728x320 upload shape" do
    courses(:algebra).cover_image.attach(io: file_fixture("poster.png").open, filename: "cover.png", content_type: "image/png")

    get subject_path(subjects(:math))

    assert_response :success
    assert_select "img[class~=?]", "aspect-[728/320]"
    assert_select "img[class~=h-40]", count: 0
  end
end
