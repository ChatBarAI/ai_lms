require "test_helper"

class MaterialDesignRevisionsControllerTest < ActionDispatch::IntegrationTest
  test "creating a revision redirects to the designs page" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Material</body></html>"
    )
    configuration = AiModelConfiguration.create!(
      name: "Test model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "secret"
    )

    post course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    ), params: {
      material_design_revision: {
        request: "Improve the layout",
        ai_model_configuration_id: configuration.id
      }
    }

    assert_redirected_to course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    )
    assert_equal "Design revision queued.", flash[:notice]
  end

  test "creating a revision still enqueues generation when the cable adapter cannot load" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Material</body></html>"
    )
    configuration = AiModelConfiguration.create!(
      name: "Test model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "secret"
    )
    broadcast_failure = ->(*) { raise Gem::LoadError, "Cannot load the Redis adapter" }

    ActionCable.server.stub(:broadcast, broadcast_failure) do
      assert_enqueued_jobs 1, only: MaterialDesignGenerationJob do
        post course_lesson_lesson_material_material_design_revisions_path(
          material.lesson.course, material.lesson, material
        ), params: {
          material_design_revision: {
            request: "Improve the layout", ai_model_configuration_id: configuration.id
          }
        }
      end
    end

    revision = material.material_design_revisions.sole
    assert revision.queued?
    assert_enqueued_with(job: MaterialDesignGenerationJob, args: [ revision.id ])
    assert_redirected_to course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    )
    assert_equal "Design revision queued.", flash[:notice]
  end

  test "does not queue a second active generation for the same material" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Material</body></html>"
    )
    configuration = AiModelConfiguration.create!(
      name: "Test model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "secret"
    )
    material.material_design_revisions.create!(
      ai_model_configuration: configuration, created_by: users(:instructor),
      request: "First design", status: "generating"
    )

    assert_no_difference("MaterialDesignRevision.count") do
      post course_lesson_lesson_material_material_design_revisions_path(
        material.lesson.course, material.lesson, material
      ), params: {
        material_design_revision: {
          request: "Second design", ai_model_configuration_id: configuration.id
        }
      }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "already has a design generation in progress"
  end

  test "new revision identifies an accepted parent as the source" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Accepted material</body></html>"
    )
    configuration = AiModelConfiguration.create!(
      name: "Test model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "secret"
    )
    revision = material.material_design_revisions.create!(
      ai_model_configuration: configuration, created_by: users(:instructor),
      request: "Improve the layout", status: "accepted", accepted_at: Time.current,
      sanitized_html: "<html><body>Accepted revision</body></html>"
    )

    get new_course_lesson_lesson_material_material_design_revision_path(
      material.lesson.course, material.lesson, material, parent_revision_id: revision.id
    )

    assert_response :success
    assert_select "span", text: "Accepted version", count: 2
    assert_select "textarea[name='material_design_revision[request]'][required]" \
                  "[placeholder='Previous request: Improve the layout']", text: ""
    assert_select "button.ai-design-action[type='submit']", text: "Generate revision"
  end

  test "designs page uses the AI icon on the generate revision link" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Material</body></html>"
    )

    get course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    )

    assert_response :success
    assert_select "a.ai-design-action[href='#{new_course_lesson_lesson_material_material_design_revision_path(material.lesson.course, material.lesson, material)}']",
                  text: "Generate revision"
    assert_select "[data-controller='material-design-revisions-channel']" \
                  "[data-material-design-revisions-channel-lesson-material-id-value='#{material.id}']"
    assert_select "[data-material-design-revisions-channel-target='announcement'][aria-live='polite']"
    assert_select "aside[data-controller~='design-asset-drop']" \
                  "[data-action*='drop->design-asset-drop#drop']", count: 1
  end

  test "image thumbnails open accessible preview dialogs" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Material</body></html>"
    )
    asset = MaterialDesignAsset.create!(
      lesson_material: material, created_by: users(:instructor), name: "Ruby diagram",
      file: Rack::Test::UploadedFile.new(
        Rails.root.join("test/fixtures/files/poster.png"), "image/png", true
      )
    )
    material.imported_assets.attach(
      Rack::Test::UploadedFile.new(
        Rails.root.join("test/fixtures/files/poster.png"), "image/png", true,
        original_filename: "imported-poster.png"
      )
    )

    get new_course_lesson_lesson_material_material_design_revision_path(
      material.lesson.course, material.lesson, material
    )

    assert_response :success
    assert_select "button[aria-controls='design-asset-image-preview-#{asset.id}-dialog'][aria-haspopup='dialog']",
                  count: 1
    assert_select "img[src*='v=#{asset.file.blob_id}']", minimum: 1
    assert_select "#design-asset-image-preview-#{asset.id}-dialog[role='dialog'][aria-hidden='true'] img",
                  count: 1
    assert_select "button[aria-controls='imported-image-preview-0-dialog'][aria-haspopup='dialog']", count: 1
    assert_select "#imported-image-preview-0-dialog[role='dialog'][aria-hidden='true'] img", count: 1
    assert_select "button.design-assets-panel-toggle[aria-label='Hide assets'][aria-expanded='true']" do
      assert_select ".design-assets-panel-toggle-icon[aria-hidden='true']", count: 1
      assert_select ".design-assets-panel-count", text: "2"
    end
    assert_select "aside[data-controller~='design-asset-drop']" \
                  "[data-action*='drop->design-asset-drop#drop']" \
                  "[data-design-asset-drop-image-max-bytes-value='#{MaterialDesignAsset::IMAGE_MAX_SIZE}']" \
                  "[data-design-asset-drop-video-max-bytes-value='#{MaterialDesignAsset::VIDEO_MAX_SIZE}']", count: 1 do
      assert_select "[data-design-asset-drop-target='overlay'].hidden", text: /Drop to add asset/
      assert_select "[data-design-asset-drop-target='status'][aria-live='polite'].hidden", count: 1
    end
    assert_select ".design-request-grid .design-model-field", count: 1
    assert_select "form[data-controller~='screen-capture'][data-controller~='file-preview'][data-controller~='image-crop']" do
      assert_select "input[type='file'][data-action~='change->file-preview#update'][data-action~='change->image-crop#fileChanged']", count: 1
      assert_select "[data-file-preview-target='previewContainer'].hidden img[data-file-preview-target='preview']", count: 1
      assert_select "[data-file-preview-target='filename']", count: 1
      assert_select "button[data-image-crop-target='adjustButton'].hidden", text: /Adjust image/
      assert_select "dialog[data-image-crop-target='dialog'] img[data-image-crop-target='image']", count: 1
    end
    assert_select "#add-video-asset-dialog" do
      assert_select "form[data-controller~='file-preview']"
      assert_select "input[type='file'][accept*='video/mp4']", count: 1
      assert_select "input[type='hidden'][name='material_design_asset[role]'][value='content']", count: 1
    end
    assert_select 'form[data-controller~="screen-capture"]' do
      assert_select 'button[data-action="screen-capture#selectBrowse"][aria-pressed="false"]', text: /Browse/
      assert_select 'button[data-action="screen-capture#selectCapture"][aria-pressed="false"]', text: /Capture/
      assert_select '[data-screen-capture-target="browsePanel"].hidden'
      assert_select '[data-screen-capture-target="capturePanel"].hidden'
      assert_select 'dialog[data-screen-capture-target="cropDialog"] canvas[data-screen-capture-target="cropCanvas"]'
      assert_select 'button[data-action="screen-capture#start"]', text: "Choose screen or window"
      assert_select 'select[data-screen-capture-target="format"] option[value="image/webp"]'
      assert_select 'select[data-screen-capture-target="format"] option[value="image/jpeg"]'
      assert_select 'input[data-screen-capture-target="quality"][type="range"]'
      assert_select 'button[data-action="screen-capture#capture"][disabled]'
      assert_select 'button[data-action="screen-capture#useCrop"][disabled]', text: "Use selected area"
      assert_select 'input[type="submit"][data-screen-capture-target="submitButton"][disabled]'
    end
    assert_includes response.body, "dark:bg-indigo-950/50"
    assert_includes response.body, "dark:bg-gray-800"
  end

  test "blank AI starter material is presented as having no source document" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "New AI material", kind: :raw_html_iframe,
      raw_html_content: LessonMaterial::AI_DESIGN_STARTER_HTML
    )

    get source_preview_course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    )

    assert_response :success
    assert_includes response.body, "No source document. This revision will start from zero."
  end

  test "rich text material is rendered as the source preview" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Trix material", kind: :html,
      body: "<h2>Ruby blocks</h2><p>Blocks can receive arguments.</p>"
    )

    get source_preview_course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    )

    assert_response :success
    assert_select "h2", text: "Ruby blocks"
    assert_select "p", text: "Blocks can receive arguments."
  end

  test "owner deletes a revision without changing the material" do
    sign_in users(:instructor)
    material = LessonMaterial.create!(
      lesson: lessons(:intro), title: "Designed material", kind: :raw_html_iframe,
      raw_html_content: "<html><body>Applied material</body></html>"
    )
    configuration = AiModelConfiguration.create!(
      name: "Test model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "secret"
    )
    revision = material.material_design_revisions.create!(
      ai_model_configuration: configuration, created_by: users(:instructor),
      request: "Improve the layout", status: "ready",
      sanitized_html: "<html><body>Revision</body></html>"
    )

    assert_difference("MaterialDesignRevision.count", -1) do
      delete course_lesson_lesson_material_material_design_revision_path(
        material.lesson.course, material.lesson, material, revision
      )
    end

    assert_redirected_to course_lesson_lesson_material_material_design_revisions_path(
      material.lesson.course, material.lesson, material
    )
    assert_includes material.reload.raw_html_content, "Applied material"
  end
end
