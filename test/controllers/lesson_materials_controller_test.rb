require "test_helper"

class LessonMaterialsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @course  = courses(:algebra)
    @lesson  = lessons(:intro)
    @material = LessonMaterial.create!(lesson: @lesson, title: "Pre-read", kind: :html,
                                       body: "<p>read this</p>", required: true)
  end

  # ---------------------------------------------------------------------------
  # Guest (unauthenticated)
  # ---------------------------------------------------------------------------

  test "guest can view index of materials on a published lesson" do
    get course_lesson_lesson_materials_path(@course, @lesson)
    assert_response :success
  end

  test "guest can view a published material" do
    get course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_response :success
    assert_select "#material-#{@material.id}[data-expanded='true']"
    assert_select "#material-#{@material.id}[data-collapsible-storage-key-value='material-expanded:guest:#{@material.id}']"
  end

  test "guest sees a youtube video URL material as an iframe" do
    material = LessonMaterial.create!(
      lesson: @lesson,
      title: "YouTube clip",
      kind: :video_url,
      url: "https://youtu.be/Hla6u6WpRE0?si=OEhPSA0s1EZog4ws"
    )

    get course_lesson_lesson_material_path(@course, @lesson, material)

    assert_response :success
    assert_select "iframe[src^='https://www.youtube.com/embed/Hla6u6WpRE0']", count: 1
    assert_select "video", count: 0
  end

  test "guest can start a ChatBar material with its stored prompt" do
    material = LessonMaterial.create!(
      lesson: @lesson,
      title: "Guided discussion",
      kind: :chatbar,
      chatbar_token: "material-chatbar-token",
      chatbar_prompt: "Help me compare the two methods"
    )

    get course_lesson_lesson_material_path(@course, @lesson, material)

    assert_response :success
    assert_select "#cbai_launcher_#{@lesson.id}", count: 0
    assert_select "#material-#{material.id} [data-controller='chatbar-material'][data-chatbar-material-token-value=?][data-chatbar-material-prompt-value=?]", material.chatbar_token, material.chatbar_prompt
    assert_select "button[data-action='click->chatbar-material#start']", text: /Start conversation/
    assert_select "[data-chatbar-material-target='intro'] .aspect-video", count: 0
    assert_select "#material-#{material.id} .hidden[data-chatbar-material-target='mount']", count: 1
  end

  test "ChatBar poster contains the start button on the material and lesson pages" do
    material = create_chatbar_with_poster

    [ course_lesson_lesson_material_path(@course, @lesson, material), course_lesson_path(@course, @lesson) ].each do |path|
      get path

      assert_response :success
      assert_select "#material-#{material.id} [data-chatbar-material-target='intro'] .relative.aspect-video" do
        assert_select "img.object-cover[src*=?]", "/rails/active_storage/representations/proxy/"
        assert_select ".absolute.inset-0 button[data-chatbar-material-target='startButton']", text: /Start conversation/, count: 1
      end
    end
  end

  test "instructor selects columns with description first and poster second" do
    material = create_chatbar_with_poster
    sign_in users(:instructor)

    patch course_lesson_lesson_material_path(@course, @lesson, material), params: {
      lesson_material: { chatbar_layout: "columns", body: "Prepare for the interview" }
    }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal "columns", material.reload.chatbar_layout

    get edit_course_lesson_lesson_material_path(@course, @lesson, material)
    assert_select "select[name='lesson_material[chatbar_layout]'] option[value='columns'][selected]"

    [ course_lesson_lesson_material_path(@course, @lesson, material), course_lesson_path(@course, @lesson) ].each do |path|
      get path
      assert_response :success
      assert_select "#material-#{material.id} [data-chatbar-material-target='intro'].grid.grid-cols-1[class~='md:grid-cols-2']" do
        assert_select "> div:first-child", text: /Prepare for the interview/
        assert_select "> div:nth-child(2).aspect-video" do
          assert_select "img.object-cover"
          assert_select "button[data-chatbar-material-target='startButton']", text: /Start conversation/
        end
      end
    end

    patch course_lesson_lesson_material_path(@course, @lesson, material),
          params: { lesson_material: { chatbar_layout: "stacked" } }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    get course_lesson_lesson_material_path(@course, @lesson, material)
    assert_select "[data-chatbar-material-target='intro'].space-y-4"
  end

  test "instructor can upload and replace a ChatBar poster" do
    sign_in users(:instructor)
    ChatbarTokenVerifier.stub(:verify!, true) do
      post course_lesson_lesson_materials_path(@course, @lesson), params: {
        lesson_material: { title: "Role play", kind: "chatbar", chatbar_token: "role-play",
                           chatbar_prompt: "Begin the interview", poster_image: poster_upload }
      }
    end

    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    material = @lesson.lesson_materials.order(:id).last
    assert material.poster_image.attached?
    original_blob_id = material.poster_image.blob_id

    get edit_course_lesson_lesson_material_path(@course, @lesson, material)
    assert_response :success
    assert_select "input[type='file'][name='lesson_material[poster_image]']"
    assert_select "input[type='checkbox'][name='lesson_material[remove_poster_image]']"

    patch course_lesson_lesson_material_path(@course, @lesson, material), params: {
      lesson_material: { poster_image: poster_upload, remove_poster_image: "1" }
    }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_not_equal original_blob_id, material.reload.poster_image.blob_id
  end

  test "poster is retained on normal edits and failed removal then removed on a valid save" do
    material = create_chatbar_with_poster
    original_blob_id = material.poster_image.blob_id
    sign_in users(:instructor)

    patch course_lesson_lesson_material_path(@course, @lesson, material),
          params: { lesson_material: { title: "Updated role play", poster_image: "" } }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal original_blob_id, material.reload.poster_image.blob_id

    patch course_lesson_lesson_material_path(@course, @lesson, material),
          params: { lesson_material: { title: "", remove_poster_image: "1" } }
    assert_response :unprocessable_entity
    assert_equal original_blob_id, material.reload.poster_image.blob_id

    patch course_lesson_lesson_material_path(@course, @lesson, material),
          params: { lesson_material: { remove_poster_image: "1" } }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_not material.reload.poster_image.attached?
  end

  test "invalid poster upload renders errors and preserves the saved poster" do
    material = create_chatbar_with_poster
    original_blob_id = material.poster_image.blob_id
    sign_in users(:instructor)

    patch course_lesson_lesson_material_path(@course, @lesson, material), params: {
      lesson_material: { poster_image: Rack::Test::UploadedFile.new(
        Rails.root.join("test/fixtures/files/clip.mp4"), "video/mp4", true
      ) }
    }

    assert_response :unprocessable_entity
    assert_select "li", text: /Poster image/
    assert_equal original_blob_id, material.reload.poster_image.blob_id
  end

  test "another instructor cannot remove a ChatBar poster" do
    material = create_chatbar_with_poster
    sign_in users(:other_instructor)

    patch course_lesson_lesson_material_path(@course, @lesson, material),
          params: { lesson_material: { remove_poster_image: "1" } }

    assert_redirected_to root_path
    assert material.reload.poster_image.attached?
  end

  test "guest can view a published Google document with restrictive headers" do
    material = LessonMaterial.create!(
      lesson: @lesson,
      title: "Imported document",
      kind: :google_doc,
      raw_html_content: "<!doctype html><html><body><p>Hello</p></body></html>"
    )

    get document_course_lesson_lesson_material_path(@course, @lesson, material)

    assert_response :success
    assert_equal "text/html", response.media_type
    assert_includes response.headers["Content-Security-Policy"], "script-src 'none'"
    assert_includes response.headers["Content-Security-Policy"], "media-src 'self'"
    assert_includes response.headers["Content-Security-Policy"], "frame-ancestors 'self'"
    assert_nil response.headers["X-Frame-Options"]
    assert_includes response.body, "<p>Hello</p>"
  end

  test "guest can view published isolated raw HTML through the document endpoint" do
    material = LessonMaterial.create!(
      lesson: @lesson,
      title: "Isolated document",
      kind: :raw_html_iframe,
      raw_html_content: "<style>.card { color: red; }</style><p class=\"card\">Hello</p>"
    )

    get document_course_lesson_lesson_material_path(@course, @lesson, material)

    assert_response :success
    assert_includes response.headers["Content-Security-Policy"], "script-src 'none'"
    assert_includes response.body, ".card { color: red; }"
    assert_includes response.body, '<p class="card">Hello</p>'
  end

  test "switching an iframe material to inline reapplies the inline policy" do
    sign_in users(:instructor)
    safe_style = "padding:clamp(28px,5vw,48px);box-shadow:0 8px 24px rgba(18,23,42,0.10);"

    [ false, true ].each do |resubmit_html|
      material = LessonMaterial.create!(
        lesson: @lesson, title: "Switch modes", kind: :raw_html_iframe,
        raw_html_content: <<~HTML
          <html><head><style>body { position: fixed; } .card { color: red; }</style></head>
          <body><div class="card" style="#{safe_style}">Story</div></body></html>
        HTML
      )
      assert_includes material.reload.raw_html_content, "position: fixed"

      attributes = { kind: "raw_html" }
      if resubmit_html
        attributes[:raw_html_content] = material.raw_html_content + <<~HTML
          <script>alert(1)</script><iframe src="https://tracker.example"></iframe>
          <p onclick="alert(1)" style="position:fixed;background:url(https://tracker.example/pixel)">Added text</p>
        HTML
      end

      patch course_lesson_lesson_material_path(@course, @lesson, material),
            params: { lesson_material: attributes }

      assert_redirected_to edit_course_lesson_path(@course, @lesson)
      assert material.reload.raw_html?
      fragment = Nokogiri::HTML5.fragment(material.raw_html_content)
      assert_empty fragment.css("style, script, iframe, [onclick]")
      assert_not_includes material.raw_html_content, "position"
      assert_not_includes material.raw_html_content, "tracker.example"
      assert_equal safe_style, fragment.at_css(".card")["style"]

      get course_lesson_lesson_material_path(@course, @lesson, material)

      assert_response :success
      assert_select "#material-#{material.id}" do
        assert_select "style, script, iframe, [onclick]", count: 0
        assert_select ".card[style=?]", safe_style, text: "Story"
      end
    end
  end

  test "guest can view a published web-page snapshot through the document endpoint" do
    material = LessonMaterial.create!(
      lesson: @lesson,
      title: "Web snapshot",
      kind: :web_page,
      url: "https://example.com/article",
      raw_html_content: "<!doctype html><html><body><p>Snapshot</p></body></html>"
    )

    get document_course_lesson_lesson_material_path(@course, @lesson, material)

    assert_response :success
    assert_includes response.headers["Content-Security-Policy"], "connect-src 'none'"
    assert_includes response.body, "<p>Snapshot</p>"
  end

  test "guest is redirected to sign-in when creating" do
    post course_lesson_lesson_materials_path(@course, @lesson),
         params: { lesson_material: { title: "X", kind: "html", body: "x" } }
    assert_redirected_to new_user_session_path
  end

  test "guest is redirected to sign-in when updating" do
    patch course_lesson_lesson_material_path(@course, @lesson, @material),
          params: { lesson_material: { title: "Hacked" } }
    assert_redirected_to new_user_session_path
  end

  test "guest is redirected to sign-in when destroying" do
    delete course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to new_user_session_path
  end

  test "guest is redirected to sign-in when acknowledging" do
    post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to new_user_session_path
  end

  test "guest is redirected to sign-in when reordering" do
    post reorder_course_lesson_lesson_materials_path(@course, @lesson),
         params: { ids: [ @material.id ] }
    assert_redirected_to new_user_session_path
  end

  # ---------------------------------------------------------------------------
  # Enrolled student — read-only, no mutation
  # ---------------------------------------------------------------------------

  test "enrolled student can view a published material" do
    sign_in users(:student)
    get course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_response :success
    assert_select "#material-#{@material.id}[data-collapsible-storage-key-value='material-expanded:#{users(:student).id}:#{@material.id}']"
  end

  test "enrolled student cannot create a material" do
    sign_in users(:student)
    post course_lesson_lesson_materials_path(@course, @lesson),
         params: { lesson_material: { title: "X", kind: "html", body: "x" } }
    assert_redirected_to root_path
  end

  test "enrolled student cannot update a material" do
    sign_in users(:student)
    patch course_lesson_lesson_material_path(@course, @lesson, @material),
          params: { lesson_material: { title: "Hacked" } }
    assert_redirected_to root_path
  end

  test "enrolled student cannot destroy a material" do
    sign_in users(:student)
    delete course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to root_path
  end

  test "enrolled student cannot reorder materials" do
    sign_in users(:student)
    post reorder_course_lesson_lesson_materials_path(@course, @lesson),
         params: { ids: [ @material.id ] }
    assert_redirected_to root_path
  end

  test "student cannot view material on a draft lesson" do
    draft_material = LessonMaterial.create!(lesson: lessons(:draft_lesson), title: "Draft R",
                                            kind: :html, body: "x")
    sign_in users(:student)
    get course_lesson_lesson_material_path(@course, lessons(:draft_lesson), draft_material)
    assert_redirected_to root_path
  end

  # ---------------------------------------------------------------------------
  # Unenrolled student
  # ---------------------------------------------------------------------------

  test "unenrolled student is redirected with alert when acknowledging" do
    sign_in users(:other_student)
    post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to course_lesson_path(@course, @lesson)
    follow_redirect!
    assert_match "Enrol", flash[:alert].to_s
  end

  # ---------------------------------------------------------------------------
  # Owner instructor — full CRUD
  # ---------------------------------------------------------------------------

  test "instructor can get new material form" do
    sign_in users(:instructor)
    get new_course_lesson_lesson_material_path(@course, @lesson)
    assert_response :success
    assert_select 'input[name="lesson_material[open_by_default]"][type="checkbox"][checked]'
    assert_select 'input[name="lesson_material[required]"][type="checkbox"]', count: 1
    assert_select 'input[name="lesson_material[required]"][type="checkbox"][checked]', count: 0
    assert_select "button", text: /Insert HTML/, count: 1
    assert_select 'input[name="lesson_material[chatbar_token]"][type="password"][placeholder=?]', "Leave blank to use this lesson's ChatBar token"
    assert_select 'input[name="lesson_material[chatbar_token]"][value]', count: 0
    assert_not_includes response.body, @lesson.cbai_token
    assert_select 'label[for="lesson_material_chatbar_token"][title=?]', "Prefilled with this lesson's ChatBar token. Replace it to use a different ChatBar for this material."
  end

  test "new material form does not describe an empty token as prefilled" do
    lesson = lessons(:advanced)
    sign_in users(:instructor)

    get new_course_lesson_lesson_material_path(@course, lesson)

    assert_response :success
    assert_select 'input[name="lesson_material[chatbar_token]"][value]', count: 0
    assert_select 'label[for="lesson_material_chatbar_token"][title]', count: 0
  end

  test "material form submits without turbo so validation errors stay visible" do
    sign_in users(:instructor)
    get new_course_lesson_lesson_material_path(@course, @lesson)

    assert_response :success
    assert_select "form[data-turbo=?]", "false"
    assert_select "form[data-action*='submit->material-kind']", count: 0
  end

  test "new material form offers the AI designer as a kind instead of a separate action" do
    sign_in users(:instructor)
    get new_course_lesson_lesson_material_path(@course, @lesson)

    assert_select 'select[name="lesson_material[kind]"] option[value="ai_designed"]', text: "AI-designed page"
    assert_select 'input[type="submit"][name="start_ai_design"]', count: 0
  end

  test "new material form offers copying as a kind and opens its source in a dialog" do
    sign_in users(:instructor)
    get new_course_lesson_lesson_material_path(@course, @lesson)

    assert_select 'select[name="lesson_material[kind]"] option[value="copy"]', text: "Create from copy"
    assert_select "form[action='#{course_lesson_lesson_materials_path(@course, @lesson)}']"
    assert_select "#copy-material-dialog[role='dialog'][aria-hidden='true']" do
      assert_select "select[name='source_course_id'] option[value='#{@course.id}']", text: @course.title
      assert_select ".hidden[data-material-copy-selector-target='lessonGroup'] select[name='source_lesson_id'][disabled]"
      assert_select ".hidden[data-material-copy-selector-target='materialGroup'] select[name='source_material_id'][disabled]"
      assert_select "[data-material-copy-selector-catalog-value*='Pre-read']"
    end
  end

  test "instructor creates an html material" do
    sign_in users(:instructor)
    assert_difference("LessonMaterial.count", 1) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "New material", kind: "html",
                                        body: "<p>hi</p>", required: "1" } }
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
  end

  test "a material added with the default setting does not lock the quiz" do
    @material.destroy!
    sign_in users(:instructor)
    post course_lesson_lesson_materials_path(@course, @lesson),
         params: { lesson_material: { title: "Optional reading", kind: "html", body: "<p>hi</p>" } }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_not @lesson.lesson_materials.find_by!(title: "Optional reading").required?
    sign_out users(:instructor)

    sign_in users(:student)
    get course_lesson_path(@course, @lesson)

    assert_response :success
    assert_select "#lesson-quiz form[action=?]", submit_quiz_course_lesson_path(@course, @lesson)
    assert_no_match "Complete the required materials", response.body
  end

  test "instructor can start a new material directly with the AI designer" do
    sign_in users(:instructor)

    assert_difference("LessonMaterial.count", 1) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: {
             lesson_material: { title: "", kind: "ai_designed" }
           }
    end

    material = LessonMaterial.order(:created_at).last
    assert_equal "Untitled material", material.title
    assert material.raw_html_iframe?
    assert material.blank_ai_design_source?
    assert_redirected_to new_course_lesson_lesson_material_material_design_revision_path(
      @course, @lesson, material
    )
  end

  test "instructor can copy an owned material and open it in the AI designer" do
    sign_in users(:instructor)

    assert_difference("LessonMaterial.count", 1) do
      post copy_course_lesson_lesson_materials_path(@course, @lesson), params: {
        source_material_id: @material.id,
        copy_settings: "1",
        open_in_designer: "1"
      }
    end

    copy = LessonMaterial.order(:created_at).last
    assert_equal @material, copy.source_material
    assert_equal users(:instructor), copy.copied_by
    assert_redirected_to new_course_lesson_lesson_material_material_design_revision_path(
      @course, @lesson, copy
    )
  end

  test "instructor can create from copy through the new material form" do
    sign_in users(:instructor)

    assert_difference("LessonMaterial.count", 1) do
      post course_lesson_lesson_materials_path(@course, @lesson), params: {
        lesson_material: { title: "", kind: "copy" },
        source_material_id: @material.id,
        copy_settings: "1",
        open_in_designer: "1"
      }
    end

    copy = LessonMaterial.order(:created_at).last
    assert_equal @material, copy.source_material
    assert_redirected_to new_course_lesson_lesson_material_material_design_revision_path(
      @course, @lesson, copy
    )
  end

  test "instructor cannot copy another instructor's material" do
    source = LessonMaterial.create!(
      lesson: lessons(:physics_lesson), title: "Private source", kind: :html, body: "No"
    )
    sign_in users(:instructor)

    assert_no_difference("LessonMaterial.count") do
      post copy_course_lesson_lesson_materials_path(@course, @lesson), params: {
        source_material_id: source.id
      }
    end

    assert_redirected_to root_path
  end

  test "instructor sees an import error for an invalid Google Docs ZIP" do
    sign_in users(:instructor)
    invalid_zip = Rack::Test::UploadedFile.new(
      Rails.root.join("test/fixtures/files/poster.png"),
      "application/zip",
      false,
      original_filename: "lesson.zip"
    )

    assert_no_difference("LessonMaterial.count") do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Imported", kind: "google_doc", google_doc_zip: invalid_zip } }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "not a valid Google Docs ZIP"
  end

  test "Google document HTML cannot be supplied without the importer" do
    sign_in users(:instructor)

    assert_no_difference("LessonMaterial.count") do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: {
             lesson_material: {
               title: "Injected",
               kind: "google_doc",
               raw_html_content: "<script>alert('no')</script>"
             }
           }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "must be imported from a Google Docs Web Page ZIP"
  end

  test "instructor creates an image upload material" do
    sign_in users(:instructor)
    image = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/poster.png"), "image/png")

    assert_difference("LessonMaterial.count", 1) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Diagram", kind: "image_upload", image_file: image } }
    end

    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert LessonMaterial.order(:created_at).last.image_file.attached?
  end

  test "instructor creates a video url material" do
    sign_in users(:instructor)

    assert_difference("LessonMaterial.count", 1) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Clip", kind: "video_url", url: "https://example.com/clip.mp4" } }
    end

    material = LessonMaterial.order(:created_at).last
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal "video_url", material.kind
    assert_equal "https://example.com/clip.mp4", material.url
  end

  test "instructor creates a ChatBar material with a separate prompt" do
    sign_in users(:instructor)

    verified = []
    ChatbarTokenVerifier.stub(:verify!, ->(token) { verified << token; true }) do
      assert_difference("LessonMaterial.count", 1) do
        post course_lesson_lesson_materials_path(@course, @lesson),
             params: { lesson_material: { title: "Discuss", kind: "chatbar", chatbar_token: " different-chatbar ", chatbar_prompt: "Start with a worked example" } }
      end
    end
    assert_equal [ "different-chatbar" ], verified

    material = LessonMaterial.order(:created_at).last
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert material.chatbar?
    assert_equal "different-chatbar", material.chatbar_token
    assert_equal "Start with a worked example", material.chatbar_prompt
    assert_nil material.url
  end

  test "ChatBar material uses the lesson token when the masked field is left blank" do
    sign_in users(:instructor)

    ChatbarTokenVerifier.stub(:verify!, ->(*) { flunk "lesson token should not need verification" }) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Discuss", kind: "chatbar", chatbar_token: "", chatbar_prompt: "Hi" } }
    end

    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal @lesson.cbai_token, LessonMaterial.order(:created_at).last.chatbar_token
  end

  test "ChatBar material with an unrecognised token is not saved" do
    sign_in users(:instructor)

    ChatbarTokenVerifier.stub(:verify!, ->(*) { raise ChatbarTokenVerifier::Error, "was not recognised by ChatBar AI. Check the token and try again" }) do
      assert_no_difference("LessonMaterial.count") do
        post course_lesson_lesson_materials_path(@course, @lesson),
             params: { lesson_material: { title: "Discuss", kind: "chatbar", chatbar_token: "not-a-real-token", chatbar_prompt: "Hi" } }
      end
    end

    assert_response :unprocessable_entity
    assert_match "was not recognised by ChatBar AI", response.body
    assert_not_includes response.body, "not-a-real-token"
  end

  test "retrying a failed ChatBar material save keeps the token that was entered" do
    sign_in users(:instructor)

    ChatbarTokenVerifier.stub(:verify!, ->(*) { true }) do
      assert_no_difference("LessonMaterial.count") do
        post course_lesson_lesson_materials_path(@course, @lesson),
             params: { lesson_material: { title: "", kind: "chatbar", chatbar_token: "other-chatbar", chatbar_prompt: "Hi" } }
      end
    end
    assert_response :unprocessable_entity
    assert_not_includes response.body, "other-chatbar"
    assert_select 'input[name="lesson_material[chatbar_token]"][placeholder=?]', "Token entered — leave blank to keep it"
    pending = css_select('input[type="hidden"][name="lesson_material[pending_chatbar_token]"]').first
    assert pending, "expected the entered token to be carried forward"

    ChatbarTokenVerifier.stub(:verify!, ->(*) { true }) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Discuss", kind: "chatbar", chatbar_token: "", chatbar_prompt: "Hi",
                                        pending_chatbar_token: pending["value"] } }
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal "other-chatbar", LessonMaterial.order(:created_at).last.chatbar_token
  end

  test "retrying a failed ChatBar material edit keeps the new token instead of the saved one" do
    material = @lesson.lesson_materials.create!(title: "Role play", kind: :chatbar, chatbar_token: "saved-token", chatbar_prompt: "Hi")
    sign_in users(:instructor)

    ChatbarTokenVerifier.stub(:verify!, ->(*) { true }) do
      patch course_lesson_lesson_material_path(@course, @lesson, material),
            params: { lesson_material: { title: "", chatbar_token: "replacement-token" } }
    end
    assert_response :unprocessable_entity
    pending = css_select('input[type="hidden"][name="lesson_material[pending_chatbar_token]"]').first

    ChatbarTokenVerifier.stub(:verify!, ->(*) { true }) do
      patch course_lesson_lesson_material_path(@course, @lesson, material),
            params: { lesson_material: { title: "Role play", chatbar_token: "", pending_chatbar_token: pending["value"] } }
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal "replacement-token", material.reload.chatbar_token
  end

  test "a pending token from another material is ignored" do
    other = @lesson.lesson_materials.create!(title: "Other", kind: :chatbar, chatbar_token: "other-saved", chatbar_prompt: "Hi")
    material = @lesson.lesson_materials.create!(title: "Role play", kind: :chatbar, chatbar_token: "saved-token", chatbar_prompt: "Hi")
    sign_in users(:instructor)

    ChatbarTokenVerifier.stub(:verify!, ->(*) { true }) do
      patch course_lesson_lesson_material_path(@course, @lesson, other),
            params: { lesson_material: { title: "", chatbar_token: "leaked-token" } }
    end
    pending = css_select('input[type="hidden"][name="lesson_material[pending_chatbar_token]"]').first

    patch course_lesson_lesson_material_path(@course, @lesson, material),
          params: { lesson_material: { title: "Renamed", chatbar_token: "", pending_chatbar_token: pending["value"] } }
    assert_equal "saved-token", material.reload.chatbar_token
  end

  test "a rejected token is not carried forward" do
    sign_in users(:instructor)

    ChatbarTokenVerifier.stub(:verify!, ->(*) { raise ChatbarTokenVerifier::Error, "was not recognised by ChatBar AI. Check the token and try again" }) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Discuss", kind: "chatbar", chatbar_token: "bad-token", chatbar_prompt: "Hi" } }
    end
    assert_response :unprocessable_entity
    assert_select 'input[name="lesson_material[pending_chatbar_token]"]', count: 0
  end

  test "editing a ChatBar material masks the saved token and keeps it when left blank" do
    material = @lesson.lesson_materials.create!(title: "Role play", kind: :chatbar, chatbar_token: "saved-secret-token", chatbar_prompt: "Hi")
    sign_in users(:instructor)

    get edit_course_lesson_lesson_material_path(@course, @lesson, material)
    assert_response :success
    assert_select 'input[name="lesson_material[chatbar_token]"][type="password"][placeholder=?]', "Token saved — leave blank to keep it"
    assert_not_includes response.body, "saved-secret-token"

    ChatbarTokenVerifier.stub(:verify!, ->(*) { flunk "unchanged token should not be re-verified" }) do
      patch course_lesson_lesson_material_path(@course, @lesson, material),
            params: { lesson_material: { title: "Renamed", chatbar_token: "" } }
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal "saved-secret-token", material.reload.chatbar_token
    assert_equal "Renamed", material.title
  end

  test "instructor can get edit form for own material" do
    sign_in users(:instructor)
    get edit_course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_response :success
    assert_select "a[href='#{course_lesson_lesson_material_path(@course, @lesson, @material)}'][target='_blank']", text: "View material"
    assert_select "a.ai-design-action[href='#{course_lesson_lesson_material_material_design_revisions_path(@course, @lesson, @material)}']", text: "Design"
    assert_select "button", text: /Insert HTML/, count: 0
    assert_select "#material-danger-zone button[data-status-modal-dialog-id-value=delete-material-dialog]", text: "Delete material"
    assert_select "#delete-material-dialog" do
      assert_select "h3", text: "Delete this material?"
      assert_select "[data-delete-dialog-body]", text: /completion records/
      assert_select "form[action='#{course_lesson_lesson_material_path(@course, @lesson, @material)}'] input[name='_method'][value='delete']"
    end
    assert_select "#material-danger-zone h2", text: "Danger zone"
  end

  test "material lists link to Edit but have no Delete button" do
    sign_in users(:instructor)
    delete_form = "form[action='#{course_lesson_lesson_material_path(@course, @lesson, @material)}'] input[name='_method'][value='delete']"

    get course_lesson_lesson_materials_path(@course, @lesson)
    assert_response :success
    assert_select "a[href='#{edit_course_lesson_lesson_material_path(@course, @lesson, @material)}']", text: "Edit"
    assert_select delete_form, count: 0

    get edit_course_lesson_path(@course, @lesson)
    assert_response :success
    assert_select "li[data-material-id='#{@material.id}'] a", text: "Edit"
    assert_select delete_form, count: 0
  end

  test "instructor can update own material" do
    sign_in users(:instructor)
    patch course_lesson_lesson_material_path(@course, @lesson, @material),
          params: { lesson_material: { title: "Updated Title" } }
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert_equal "Updated Title", @material.reload.title
  end

  test "instructor can configure a material to open by default" do
    sign_in users(:instructor)
    patch course_lesson_lesson_material_path(@course, @lesson, @material),
          params: { lesson_material: { open_by_default: "1" } }

    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    assert @material.reload.open_by_default?
  end

  test "lesson material uses its configured default display state" do
    @material.update!(open_by_default: false)
    get course_lesson_path(@course, @lesson)
    assert_select "#material-#{@material.id}[data-expanded='false']"

    @material.update!(open_by_default: true)
    get course_lesson_path(@course, @lesson)
    assert_select "#material-#{@material.id}[data-expanded='true']"
  end

  test "instructor can destroy own material" do
    sign_in users(:instructor)
    assert_difference("LessonMaterial.count", -1) do
      delete course_lesson_lesson_material_path(@course, @lesson, @material)
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
    follow_redirect!
    assert_select "#lesson-materials-editor[data-expanded='true']"
  end

  test "instructor can reorder materials" do
    m2 = LessonMaterial.create!(lesson: @lesson, title: "Second", kind: :html, body: "x")
    sign_in users(:instructor)
    post reorder_course_lesson_lesson_materials_path(@course, @lesson),
         params: { ids: [ m2.id, @material.id ] }
    assert_response :no_content
    assert_equal 1, m2.reload.position
    assert_equal 2, @material.reload.position
  end

  # ---------------------------------------------------------------------------
  # Non-owner instructor — all mutations denied
  # ---------------------------------------------------------------------------

  test "non-owner instructor cannot create material" do
    sign_in users(:other_instructor)
    post course_lesson_lesson_materials_path(@course, @lesson),
         params: { lesson_material: { title: "X", kind: "html", body: "x" } }
    assert_redirected_to root_path
  end

  test "non-owner instructor cannot get edit form" do
    sign_in users(:other_instructor)
    get edit_course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to root_path
  end

  test "non-owner instructor cannot update material" do
    sign_in users(:other_instructor)
    patch course_lesson_lesson_material_path(@course, @lesson, @material),
          params: { lesson_material: { title: "Hacked" } }
    assert_redirected_to root_path
  end

  test "non-owner instructor cannot destroy material" do
    sign_in users(:other_instructor)
    delete course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to root_path
  end

  test "non-owner instructor cannot reorder materials" do
    sign_in users(:other_instructor)
    post reorder_course_lesson_lesson_materials_path(@course, @lesson),
         params: { ids: [ @material.id ] }
    assert_redirected_to root_path
  end

  # ---------------------------------------------------------------------------
  # Admin — unrestricted
  # ---------------------------------------------------------------------------

  test "admin can create a material" do
    sign_in users(:admin)
    assert_difference("LessonMaterial.count", 1) do
      post course_lesson_lesson_materials_path(@course, @lesson),
           params: { lesson_material: { title: "Admin material", kind: "html", body: "x" } }
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
  end

  test "admin can destroy any material" do
    sign_in users(:admin)
    assert_difference("LessonMaterial.count", -1) do
      delete course_lesson_lesson_material_path(@course, @lesson, @material)
    end
    assert_redirected_to edit_course_lesson_path(@course, @lesson)
  end

  # ---------------------------------------------------------------------------
  # Acknowledge — edge cases
  # ---------------------------------------------------------------------------

  test "enrolled student acknowledges a material" do
    sign_in users(:student)
    assert_difference("LessonMaterialAcknowledgement.count", 1) do
      post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    end
    assert_redirected_to course_lesson_path(@course, @lesson,
                                            anchor: "material-#{@material.id}")
    assert_equal "“Pre-read” marked as complete.", flash[:notice]
  end

  test "acknowledge notice names the material in German" do
    student = users(:student)
    student.update!(locale: "de")
    sign_in student

    post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)

    assert_equal "„Pre-read“ als abgeschlossen markiert.", flash[:notice]
  end

  test "double-acknowledge is idempotent" do
    enrollment = enrollments(:student_in_algebra)
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollment)
    sign_in users(:student)
    assert_no_difference("LessonMaterialAcknowledgement.count") do
      post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    end
    assert_redirected_to course_lesson_path(@course, @lesson,
                                            anchor: "material-#{@material.id}")
  end

  test "enrolled student can acknowledge a material as JSON" do
    sign_in users(:student)

    assert_difference("LessonMaterialAcknowledgement.count", 1) do
      post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material),
           as: :json
    end

    assert_response :success
    assert_equal true, response.parsed_body["acknowledged"]
    assert_equal false, response.parsed_body["lesson_completed"]
    assert progresses(:student_intro).reload.in_progress?
    assert_equal 20, progresses(:student_intro).completion_percentage
  end

  test "JSON acknowledgement reports only the click that unlocks the quiz" do
    lesson = @course.lessons.create!(title: "Two readings", position: 98, published_at: Time.current)
    first = lesson.lesson_materials.create!(title: "First", kind: :html, body: "One", required: true)
    second = lesson.lesson_materials.create!(title: "Second", kind: :html, body: "Two", required: true)
    optional = lesson.lesson_materials.create!(title: "Extra", kind: :html, body: "Three", required: false)
    Question.create!(lesson: lesson, prompt: "What did you read?", kind: :free_text)
    sign_in users(:student)

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, first), as: :json
    assert_response :success
    assert_equal false, response.parsed_body["quiz_unlocked"]
    assert_equal true, response.parsed_body["progress_changed"]

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, second), as: :json
    assert_response :success
    assert_equal true, response.parsed_body["quiz_unlocked"]
    assert_equal true, response.parsed_body["progress_changed"]

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, second), as: :json
    assert_equal false, response.parsed_body["quiz_unlocked"]
    assert_equal false, response.parsed_body["progress_changed"]

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, optional), as: :json
    assert_equal false, response.parsed_body["quiz_unlocked"]
    assert_equal false, response.parsed_body["progress_changed"]
  end

  test "JSON acknowledgement never reports an unlock when the quiz had no required materials to lock it" do
    lesson = @course.lessons.create!(title: "Optional readings", position: 97, published_at: Time.current)
    first = lesson.lesson_materials.create!(title: "First", kind: :html, body: "One", required: false)
    second = lesson.lesson_materials.create!(title: "Second", kind: :html, body: "Two", required: false)
    sign_in users(:student)

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, first), as: :json
    assert_equal false, response.parsed_body["quiz_unlocked"]
    assert_equal true, response.parsed_body["progress_changed"]

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, second), as: :json
    assert_equal false, response.parsed_body["quiz_unlocked"]
    assert_equal true, response.parsed_body["progress_changed"]
  end

  test "JSON acknowledgement of an already saved material succeeds without a duplicate" do
    sign_in users(:student)
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))

    assert_no_difference("LessonMaterialAcknowledgement.count") do
      post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material), as: :json
    end

    assert_response :success
    assert_equal true, response.parsed_body["acknowledged"]
    assert_equal false, response.parsed_body["quiz_unlocked"]
  end

  test "last material acknowledgement completes a lesson without a quiz" do
    lesson = @course.lessons.create!(title: "Reading only", position: 99, published_at: Time.current)
    material = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this", required: true)
    sign_in users(:student)

    post acknowledge_course_lesson_lesson_material_path(@course, lesson, material), as: :json

    assert_response :success
    assert_equal false, response.parsed_body["quiz_unlocked"], "a lesson without a quiz has nothing to unlock"
    assert_equal true, response.parsed_body["progress_changed"]
    assert_equal true, response.parsed_body["lesson_completed"]
    progress = enrollments(:student_in_algebra).progresses.find_by!(lesson: lesson)
    assert progress.completed?
    assert_not_nil progress.completed_at
    assert_nil progress.score

    completed_at = progress.completed_at
    post acknowledge_course_lesson_lesson_material_path(@course, lesson, material), as: :json
    assert_equal completed_at, progress.reload.completed_at
  end

  test "viewing a lesson reconciles existing material acknowledgements" do
    lesson = @course.lessons.create!(title: "Previously read", position: 99, published_at: Time.current)
    material = lesson.lesson_materials.create!(title: "Reading", kind: :html, body: "Read this", required: true)
    enrollment = enrollments(:student_in_algebra)
    LessonMaterialAcknowledgement.create!(lesson_material: material, enrollment: enrollment)
    sign_in users(:student)

    get course_lesson_path(@course, lesson)

    assert_response :success
    assert enrollment.progresses.find_by!(lesson: lesson).completed?
  end

  # ---------------------------------------------------------------------------
  # Undo "Marked as complete"
  # ---------------------------------------------------------------------------

  test "student can undo a material marked complete" do
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))
    sign_in users(:student)

    assert_difference("LessonMaterialAcknowledgement.count", -1) do
      delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    end

    assert_redirected_to course_lesson_path(@course, @lesson, anchor: "material-#{@material.id}")
    assert_equal "“Pre-read” marked as not complete.", flash[:notice]
    assert progresses(:student_intro).reload.in_progress?
  end

  test "undo of a material that was not marked complete changes nothing" do
    sign_in users(:student)

    assert_no_difference("LessonMaterialAcknowledgement.count") do
      delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    end

    assert_redirected_to course_lesson_path(@course, @lesson, anchor: "material-#{@material.id}")
  end

  test "undo is refused once the lesson is complete" do
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))
    progresses(:student_intro).update!(status: :completed)
    sign_in users(:student)

    assert_no_difference("LessonMaterialAcknowledgement.count") do
      delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    end

    assert_redirected_to course_lesson_path(@course, @lesson, anchor: "material-#{@material.id}")
    assert_match "is complete", flash[:alert]
    assert progresses(:student_intro).reload.completed?
  end

  test "undo answers JSON for the in-place Undo button" do
    @material.update!(required: false)
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))
    sign_in users(:student)

    assert_difference("LessonMaterialAcknowledgement.count", -1) do
      delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material), as: :json
    end

    assert_response :success
    body = response.parsed_body
    assert_equal false, body["acknowledged"]
    assert_equal true, body["progress_changed"]
    assert_equal false, body["quiz_locked"]
  end

  test "undo of the last required material says the quiz is locked again" do
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))
    assert @lesson.questions.exists?
    sign_in users(:student)

    delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material), as: :json

    assert_response :success
    assert_equal true, response.parsed_body["quiz_locked"]
  end

  test "undo refused because the lesson is complete answers JSON with the reason" do
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))
    progresses(:student_intro).update!(status: :completed)
    sign_in users(:student)

    assert_no_difference("LessonMaterialAcknowledgement.count") do
      delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material), as: :json
    end

    assert_response :unprocessable_entity
    assert_equal true, response.parsed_body["lesson_completed"]
    assert_match "is complete", response.parsed_body["error"]
  end

  test "guest is redirected to sign-in when undoing" do
    delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_redirected_to new_user_session_path
  end

  test "undo while AI marking is pending keeps a later pass in progress until the material is done again" do
    @lesson.update!(cbai_api_key: "test-key")
    questions(:intro_q1).update!(kind: :free_text)
    progress = progresses(:student_intro)
    progress.update!(status: :in_progress, score: nil)
    sign_in users(:student)

    post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    post submit_quiz_course_lesson_path(@course, @lesson),
         params: { answers: { questions(:intro_q1).id.to_s => "Two", questions(:intro_q2).id.to_s => "4" } }
    assert_nil progress.reload.score

    delete acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)

    client = Object.new
    client.define_singleton_method(:score_answer) { |**| 10 }
    CbaiClient.stub(:new, client) { LessonScoringJob.new.perform(progress.id, progress.quiz_attempts.pending.sole.id) }
    assert_equal 100.0, progress.reload.score.to_f
    assert progress.in_progress?

    post acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)
    assert progress.reload.completed?
  end

  test "a video material must be started before it can be marked complete" do
    video = @lesson.lesson_materials.create!(title: "Clip", kind: :video_url, url: "https://youtu.be/Hla6u6WpRE0")
    sign_in users(:student)

    get course_lesson_lesson_material_path(@course, @lesson, video)

    assert_select "#material-#{video.id}[data-material-completion-locked-value='true']"
    assert_select "form[action='#{acknowledge_course_lesson_lesson_material_path(@course, @lesson, video)}'] button[disabled]"
    assert_select "[data-material-completion-target='hint']", text: "Play the video to mark it complete."
  end

  test "a video that cannot be embedded can be marked complete straight away" do
    link = @lesson.lesson_materials.create!(title: "Link", kind: :video_url, url: "https://example.com/watch/1")
    sign_in users(:student)

    get course_lesson_lesson_material_path(@course, @lesson, link)

    assert_select "#material-#{link.id}[data-material-completion-locked-value]", count: 0
    assert_select "form[action='#{acknowledge_course_lesson_lesson_material_path(@course, @lesson, link)}'] button[disabled]", count: 0
  end

  test "undo is offered for a completed material until the lesson is complete" do
    LessonMaterialAcknowledgement.create!(lesson_material: @material, enrollment: enrollments(:student_in_algebra))
    undo = "form[action='#{acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)}']"
    sign_in users(:student)

    get course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_select "#{undo}:not([hidden]) input[name='_method'][value='delete']", count: 1

    progresses(:student_intro).update!(status: :completed)
    get course_lesson_lesson_material_path(@course, @lesson, @material)
    assert_select "#{undo} input[name='_method'][value='delete']", count: 0
  end

  test "undo is rendered hidden before the material is marked complete" do
    sign_in users(:student)

    get course_lesson_lesson_material_path(@course, @lesson, @material)

    assert_select "form[hidden][action='#{acknowledge_course_lesson_lesson_material_path(@course, @lesson, @material)}'] input[name='_method'][value='delete']", count: 1
  end

  # ---------------------------------------------------------------------------
  # Quiz gate
  # ---------------------------------------------------------------------------

  test "submit_quiz is blocked until required material is acknowledged" do
    sign_in users(:student)
    post submit_quiz_course_lesson_path(@course, @lesson),
         params: { answers: { questions(:intro_q1).id.to_s => "2" } }
    assert_redirected_to course_lesson_path(@course, @lesson)
    follow_redirect!
    assert_match "Complete the required materials", flash[:alert].to_s + @response.body
  end

  private

  def poster_upload
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/poster.png"), "image/png")
  end

  def create_chatbar_with_poster
    @lesson.lesson_materials.create!(
      title: "Role play", kind: :chatbar, chatbar_token: "role-play",
      chatbar_prompt: "Begin the interview", poster_image: poster_upload
    )
  end

  test "index shows the lesson breadcrumb" do
    sign_in users(:instructor)
    get course_lesson_lesson_materials_path(@course, @lesson)
    assert_response :success
    assert_select "nav#lesson-breadcrumb a[href=?]", course_path(@course)
    assert_select "nav#lesson-breadcrumb [aria-current='page']", text: /Intro to Algebra/
    assert_select "nav#lesson-breadcrumb a[href=?] .cb-icon[aria-hidden='true']", course_path(@course)
    assert_select "nav#lesson-breadcrumb [aria-current='page'] .cb-icon[style*='icons/default/lesson']"
  end

  test "index is drag-sortable for the lesson owner" do
    sign_in users(:instructor)
    get course_lesson_lesson_materials_path(@course, @lesson)
    assert_response :success
    assert_select "ol[data-controller=materials-sortable][data-materials-sortable-url-value=?]",
      reorder_course_lesson_lesson_materials_path(@course, @lesson)
    assert_select "li[data-material-id=?] [data-sortable-handle]", @material.id.to_s
  end

  test "index is not drag-sortable for a guest" do
    get course_lesson_lesson_materials_path(@course, @lesson)
    assert_response :success
    assert_select "[data-controller=materials-sortable]", count: 0
    assert_select "[data-sortable-handle]", count: 0
  end
end
