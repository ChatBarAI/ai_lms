require "test_helper"

class ActiveStorageAccessControlTest < ActionDispatch::IntegrationTest
  test "mandatory SSO session without proof cannot download protected files" do
    user = users(:student)
    user.update!(organization: organizations(:sso_required_org), provider: "kinde", uid: "linked")
    courses(:other_owner_course).cover_image.attach(image_upload("course-cover.png"))
    sign_in user
    get rails_blob_path(courses(:other_owner_course).cover_image)
    assert_response :unauthorized
  end

  test "anonymous user cannot access a course asset" do
    courses(:other_owner_course).cover_image.attach(image_upload("course-cover.png"))

    get rails_blob_path(courses(:other_owner_course).cover_image)

    assert_response :unauthorized
  end

  test "anonymous user can access a public course asset" do
    courses(:algebra).cover_image.attach(image_upload("course-cover.png"))

    get rails_blob_path(courses(:algebra).cover_image)

    assert_response :success
  end

  test "signed in user can access a course asset" do
    courses(:algebra).cover_image.attach(image_upload("course-cover.png"))
    sign_in users(:student)

    get rails_blob_path(courses(:algebra).cover_image)

    assert_response :success
  end

  test "signed in user cannot access a draft course asset they cannot read" do
    courses(:draft_course).cover_image.attach(image_upload("course-cover.png"))
    sign_in users(:student)

    get rails_blob_path(courses(:draft_course).cover_image)

    assert_response :forbidden
  end

  test "anonymous user cannot access a lesson asset" do
    lessons(:physics_lesson).poster_image.attach(image_upload("poster.png"))

    get rails_blob_path(lessons(:physics_lesson).poster_image)

    assert_response :unauthorized
  end

  test "signed in user cannot access a draft lesson asset they cannot read" do
    lessons(:draft_lesson).poster_image.attach(image_upload("poster.png"))
    sign_in users(:student)

    get rails_blob_path(lessons(:draft_lesson).poster_image)

    assert_response :forbidden
  end

  test "anonymous user cannot access a lesson material document" do
    material = LessonMaterial.new(lesson: lessons(:physics_lesson), title: "Notes", kind: :pdf)
    material.document.attach(
      io: StringIO.new("%PDF-1.4\n"),
      filename: "notes.pdf",
      content_type: "application/pdf"
    )
    material.save!

    get rails_blob_path(material.document)

    assert_response :unauthorized
  end

  test "signed in user cannot access a draft lesson material document they cannot read" do
    material = LessonMaterial.new(lesson: lessons(:draft_lesson), title: "Draft notes", kind: :pdf)
    material.document.attach(
      io: StringIO.new("%PDF-1.4\n"),
      filename: "draft-notes.pdf",
      content_type: "application/pdf"
    )
    material.save!
    sign_in users(:student)

    get rails_blob_path(material.document)

    assert_response :forbidden
  end

  test "lesson owner can access a material design asset" do
    asset = MaterialDesignAsset.create!(
      lesson_material: LessonMaterial.create!(
        lesson: lessons(:intro), title: "Design source", kind: :raw_html_iframe,
        raw_html_content: "<html><body>Source</body></html>"
      ),
      created_by: users(:instructor), name: "Design image", file: image_upload("poster.png")
    )
    sign_in users(:instructor)

    get rails_blob_path(asset.file)

    assert_response :success
  end

  test "signed in user cannot access a draft material design asset they cannot read" do
    asset = MaterialDesignAsset.create!(
      lesson_material: LessonMaterial.create!(
        lesson: lessons(:draft_lesson), title: "Draft design source", kind: :raw_html_iframe,
        raw_html_content: "<html><body>Draft source</body></html>"
      ),
      created_by: users(:instructor), name: "Draft design image", file: image_upload("poster.png")
    )
    sign_in users(:student)

    get rails_blob_path(asset.file)

    assert_response :forbidden
  end

  test "anonymous user cannot access a trix image attached to a lesson body" do
    blob = attach_trix_image_to(lessons(:physics_lesson))

    get rails_blob_path(blob)

    assert_response :unauthorized
  end

  test "anonymous user can access a trix image attached to a public lesson body" do
    blob = attach_trix_image_to(lessons(:intro))

    get rails_blob_path(blob)

    assert_response :success
  end

  test "public course asset is protected when guest access is disabled" do
    SiteSetting.current.update!(allow_guest_access: false)
    courses(:algebra).cover_image.attach(image_upload("course-cover.png"))

    get rails_blob_path(courses(:algebra).cover_image)

    assert_response :unauthorized
  ensure
    SiteSetting.current.update!(allow_guest_access: true)
  end

  test "anonymous user cannot access a trix image representation" do
    blob = attach_trix_image_to(lessons(:physics_lesson))
    representation = blob.representation(resize_to_limit: [ 100, 100 ])

    get rails_representation_path(representation)

    assert_response :unauthorized
  end

  test "site setting logo remains public" do
    SiteSetting.current.logo.attach(image_upload("logo.png"))

    get rails_blob_path(SiteSetting.current.logo)

    assert_response :success
  end

  test "site setting dark background logo remains public" do
    SiteSetting.current.logo_dark.attach(image_upload("logo-dark.png"))

    get rails_blob_path(SiteSetting.current.logo_dark)

    assert_response :success
  end

  test "signed in user can access their own avatar" do
    users(:student).avatar.attach(image_upload("avatar.png"))
    sign_in users(:student)

    get rails_blob_path(users(:student).avatar)

    assert_response :success
  end

  test "protected files are cached privately by the browser for an hour" do
    users(:student).avatar.attach(image_upload("avatar.png"))
    sign_in users(:student)

    get rails_blob_path(users(:student).avatar)
    assert_response :success
    assert_equal "private, max-age=3600", response.headers["Cache-Control"]
    assert_nil response.headers["Pragma"]

    # Active Storage proxies don't write the session, so re-apply the test sign-in.
    sign_in users(:student)
    get rails_representation_path(users(:student).avatar.variant(resize_to_fill: [ 160, 160 ], format: :webp))
    assert_response :success
    assert_equal "private, max-age=3600", response.headers["Cache-Control"]
  end

  test "denied protected file responses are never stored" do
    courses(:other_owner_course).cover_image.attach(image_upload("course-cover.png"))

    get rails_blob_path(courses(:other_owner_course).cover_image)

    assert_response :unauthorized
    assert_equal "private, no-store", response.headers["Cache-Control"]
    assert_equal "no-cache", response.headers["Pragma"]
  end

  test "public files keep Rails' long-lived public caching" do
    SiteSetting.current.logo.attach(image_upload("logo.png"))

    get rails_blob_path(SiteSetting.current.logo)

    assert_includes response.headers["Cache-Control"], "public"
  end

  test "direct uploads require authentication" do
    post rails_direct_uploads_path, params: {
      blob: {
        filename: "upload.png",
        byte_size: 1,
        checksum: "abc",
        content_type: "image/png"
      }
    }

    assert_response :unauthorized
  end

  test "signed in user can access unattached blob for rich text preview" do
    sign_in users(:instructor)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("preview-image-bytes"),
      filename: "preview.png",
      content_type: "image/png"
    )

    get rails_blob_path(blob)

    assert_response :success
  end

  test "anonymous user cannot access unattached blob" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("preview-image-bytes"),
      filename: "preview.png",
      content_type: "image/png"
    )

    get rails_blob_path(blob)

    assert_response :unauthorized
  end

  private

  def attach_trix_image_to(lesson)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: File.open(Rails.root.join("test/fixtures/files/poster.png")),
      filename: "trix-image.png",
      content_type: "image/png"
    )
    lesson.update!(
      body: %(<p>Image:</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
    )
    blob
  end

  def image_upload(_filename)
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/poster.png"), "image/png", true)
  end
end
