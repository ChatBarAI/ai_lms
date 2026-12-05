class LessonMaterialsController < ApplicationController
  DOCUMENT_CONTENT_SECURITY_POLICY = [
    "default-src 'none'",
    "img-src 'self' data:",
    "media-src 'self'",
    "style-src 'unsafe-inline'",
    "font-src 'none'",
    "script-src 'none'",
    "connect-src 'none'",
    "frame-src 'none'",
    "form-action 'none'",
    "base-uri 'none'",
    "frame-ancestors 'self'"
  ].join("; ").freeze

  DOCUMENT_RESPONSE_HEADERS = {
    "Content-Security-Policy" => DOCUMENT_CONTENT_SECURITY_POLICY,
    "Content-Disposition" => "inline",
    "Cache-Control" => "private, no-store",
    "Referrer-Policy" => "no-referrer",
    "X-Content-Type-Options" => "nosniff"
  }.freeze

  before_action :authenticate_user!, except: [ :index, :show, :document ]
  before_action :set_course_and_lesson
  before_action :normalize_copy_kind, only: :create
  before_action :normalize_ai_designed_kind, only: :create
  load_and_authorize_resource through: :lesson
  skip_authorize_resource only: [ :acknowledge, :unacknowledge, :reorder, :document, :copy ]
  before_action :enforce_lesson_order, only: [ :index, :show, :acknowledge, :unacknowledge, :document ]

  def index
    @lesson_materials = @lesson.lesson_materials.accessible_by(current_ability)
    @course_lessons = (can?(:update, @course) ? @course.lessons : @course.lessons.published).to_a
  end

  def show
  end

  def new
    @chatbar_token_prefilled = @lesson.cbai_token.present?
    @copy_source_catalog = copy_source_catalog
  end

  def copy
    destination = LessonMaterial.new(lesson: @lesson)
    authorize! :create, destination

    source = LessonMaterial.find(params.require(:source_material_id))
    authorize! :manage, source

    copied_material = LessonMaterialCopyService.new(
      source: source,
      destination_lesson: @lesson,
      copied_by: current_user,
      copy_settings: ActiveModel::Type::Boolean.new.cast(params[:copy_settings])
    ).call

    if ActiveModel::Type::Boolean.new.cast(params[:open_in_designer]) && copied_material.ai_designable?
      redirect_to new_course_lesson_lesson_material_material_design_revision_path(
        @course, @lesson, copied_material
      ), notice: "Material copied. Describe how the AI designer should adapt it."
    else
      redirect_to edit_course_lesson_lesson_material_path(@course, @lesson, copied_material),
                  notice: "Material copied."
    end
  rescue ActionController::ParameterMissing, ActiveRecord::RecordNotFound
    redirect_to new_course_lesson_lesson_material_path(@course, @lesson),
                alert: "Choose a material to copy."
  rescue LessonMaterialCopyService::CopyError => error
    redirect_to new_course_lesson_lesson_material_path(@course, @lesson), alert: error.message
  end

  def create
    return copy if starting_material_copy?

    @lesson_material.lesson = @lesson
    @lesson_material.chatbar_token ||= @lesson.cbai_token if @lesson_material.chatbar?
    prepare_ai_design_material if starting_ai_design?

    if persist_material
      if starting_ai_design?
        redirect_to new_course_lesson_lesson_material_material_design_revision_path(
          @course, @lesson, @lesson_material
        ), notice: "Material added. Describe what the AI designer should create."
      else
        redirect_to edit_course_lesson_path(@course, @lesson), notice: "Material added."
      end
    else
      @copy_source_catalog = copy_source_catalog
      @pending_chatbar_token = pending_chatbar_token_for_retry
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    @original_material_kind = @lesson_material.kind
    @lesson_material.assign_attributes(lesson_material_params)
    if persist_material
      redirect_to edit_course_lesson_path(@course, @lesson), notice: "Material updated."
    else
      @pending_chatbar_token = pending_chatbar_token_for_retry
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @lesson_material.destroy
    redirect_to edit_course_lesson_path(@course, @lesson, open_materials: 1),
                notice: "Material removed.", status: :see_other
  end

  def reorder
    authorize! :manage, @lesson
    ids = Array(params[:ids]).map(&:to_i)
    materials = @lesson.lesson_materials.where(id: ids).index_by(&:id)
    LessonMaterial.transaction do
      ids.each_with_index do |id, idx|
        materials[id]&.update_column(:position, idx + 1)
      end
    end
    head :no_content
  end

  def acknowledge
    authorize! :read, @lesson_material
    enrollment = current_enrollment
    unless enrollment
      respond_to do |format|
        format.html { redirect_to course_lesson_path(@course, @lesson), alert: "Enrol to mark materials as complete." }
        format.json { render json: { error: "Enrol to mark materials as complete." }, status: :unprocessable_entity }
      end
      return
    end

    quiz_unlocked = false
    progress_changed = false
    lesson_completed = false
    LessonMaterialAcknowledgement.transaction do
      progress = enrollment.progresses.find_or_create_by!(lesson: @lesson)
      progress.with_lock do
        # Looked up under the lock so a concurrent click on the same material finds
        # the saved acknowledgement instead of failing on a duplicate insert.
        ack = LessonMaterialAcknowledgement.find_or_initialize_by(lesson_material_id: @lesson_material.id, enrollment_id: enrollment.id)
        authorize! :create, ack
        # Same rule the quiz section uses, so lessons whose quiz was never locked
        # (no required materials) are not reloaded over a half-answered quiz.
        quiz_was_unlocked = @lesson.lesson_materials_complete_for?(enrollment)
        percentage_before = progress.completion_percentage
        ack.save!
        progress.refresh_material_progress!
        quiz_unlocked = !quiz_was_unlocked && @lesson.lesson_materials_complete_for?(enrollment) && @lesson.questions.exists?
        progress_changed = progress.completion_percentage != percentage_before
        lesson_completed = progress.completed?
      end
    end

    respond_to do |format|
      format.html do
        redirect_to course_lesson_path(@course, @lesson, anchor: "material-#{@lesson_material.id}"),
                    notice: t("lessons.flash.material_marked_complete", material: @lesson_material.title)
      end
      format.json { render json: { acknowledged: true, quiz_unlocked: quiz_unlocked, progress_changed: progress_changed, lesson_completed: lesson_completed } }
    end
  end

  def unacknowledge
    authorize! :read, @lesson_material
    enrollment = current_enrollment
    raise CanCan::AccessDenied unless enrollment

    lesson_completed = false
    quiz_locked = false
    progress_changed = false
    progress = enrollment.progresses.find_or_create_by!(lesson: @lesson)
    progress.with_lock do
      # A completed lesson stays completed, so its materials stay done too.
      lesson_completed = progress.completed?
      ack = LessonMaterialAcknowledgement.find_by(lesson_material_id: @lesson_material.id, enrollment_id: enrollment.id)
      if ack && !lesson_completed
        authorize! :destroy, ack
        quiz_was_unlocked = @lesson.lesson_materials_complete_for?(enrollment)
        percentage_before = progress.completion_percentage
        ack.destroy!
        # Undoing a required material locks the quiz again, so the page has to show it locked.
        quiz_locked = quiz_was_unlocked && !@lesson.lesson_materials_complete_for?(enrollment) && @lesson.questions.exists?
        progress_changed = progress.completion_percentage != percentage_before
      end
    end

    anchor = "material-#{@lesson_material.id}"
    respond_to do |format|
      if lesson_completed
        message = t("lessons.flash.material_undo_unavailable", **helpers.terms)
        format.html { redirect_to course_lesson_path(@course, @lesson, anchor: anchor), alert: message }
        format.json { render json: { acknowledged: true, lesson_completed: true, error: message }, status: :unprocessable_entity }
      else
        format.html { redirect_to course_lesson_path(@course, @lesson, anchor: anchor), notice: t("lessons.flash.material_marked_incomplete", material: @lesson_material.title) }
        format.json { render json: { acknowledged: false, quiz_locked: quiz_locked, progress_changed: progress_changed } }
      end
    end
  end

  def document
    authorize! :read, @lesson_material
    unless @lesson_material.google_doc? || @lesson_material.raw_html_iframe? || @lesson_material.web_page?
      raise ActiveRecord::RecordNotFound
    end

    DOCUMENT_RESPONSE_HEADERS.each do |name, value|
      response.headers[name] = value
    end
    response.headers.delete("X-Frame-Options")

    render html: @lesson_material.raw_html_content.to_s.html_safe,
           layout: false,
           content_type: "text/html"
  end

  private

  def copy_source_catalog
    courses = if current_user.admin?
      Course.includes(lessons: :lesson_materials).order(:title)
    else
      current_user.owned_courses.includes(lessons: :lesson_materials).order(:title)
    end

    courses.filter_map do |course|
      lessons = course.lessons.sort_by { |lesson| [ lesson.position.to_i, lesson.title.to_s ] }.filter_map do |lesson|
        materials = lesson.lesson_materials.map do |material|
          { id: material.id, title: material.title, kind: material.kind_label }
        end
        next if materials.empty?

        { id: lesson.id, title: lesson.title, materials: materials }
      end
      next if lessons.empty?

      { id: course.id, title: course.title, lessons: lessons }
    end
  end

  def set_course_and_lesson
    @course = Course.find_by(slug: params[:course_id]) || Course.find(params[:course_id])
    @lesson = @course.lessons.find(params[:lesson_id])
  end

  def lesson_material_params
    attributes = params.require(:lesson_material).permit(:title, :kind, :position, :required, :open_by_default, :body, :document, :raw_html_content, :audio_file, :url, :image_file, :video_file, :google_doc_zip, :chatbar_token, :pending_chatbar_token, :chatbar_prompt, :chatbar_layout, :poster_image, :remove_poster_image)
    # The token field is rendered masked and blank, so a blank submission keeps the saved token.
    attributes[:chatbar_token] = attributes[:chatbar_token].to_s.strip if attributes.key?(:chatbar_token)
    # After a failed save, a blank submission keeps the token entered on the previous attempt.
    pending_token = read_pending_chatbar_token(attributes.delete(:pending_chatbar_token))
    attributes[:chatbar_token] = pending_token if attributes[:chatbar_token].blank? && pending_token.present?
    attributes.delete(:chatbar_token) if attributes[:chatbar_token].blank?
    remove_poster = ActiveModel::Type::Boolean.new.cast(attributes.delete(:remove_poster_image))
    # An empty file input means keep the poster; Active Storage treats "" as removal.
    attributes.delete(:poster_image) if attributes[:poster_image].blank?
    # Apply removal on save so a failed validation keeps the existing poster.
    attributes[:poster_image] = nil if remove_poster && !attributes.key?(:poster_image)
    attributes
  end

  def starting_ai_design?
    @starting_ai_design == true
  end

  def starting_material_copy?
    @starting_material_copy == true
  end

  def normalize_copy_kind
    material_params = params[:lesson_material]
    return unless material_params&.[](:kind) == "copy"

    @starting_material_copy = true
    # Keep CanCanCan's resource loader on a valid persisted enum. The placeholder
    # is never saved because #create delegates to the copy workflow.
    material_params[:kind] = "pdf"
  end

  def normalize_ai_designed_kind
    material_params = params[:lesson_material]
    return unless material_params&.[](:kind) == "ai_designed"

    @starting_ai_design = true
    material_params[:kind] = "raw_html_iframe"
  end

  def prepare_ai_design_material
    @lesson_material.title = "Untitled material" if @lesson_material.title.blank?
    @lesson_material.kind = :raw_html_iframe
    @lesson_material.raw_html_content = LessonMaterial::AI_DESIGN_STARTER_HTML
  end

  def persist_material
    if @lesson_material.web_page? && @lesson_material.url.present?
      WebPageImportService.new(material: @lesson_material).call
      return true
    end

    if @lesson_material.google_doc?
      if @lesson_material.google_doc_zip.present?
        GoogleDocImportService.new(
          material: @lesson_material,
          upload: @lesson_material.google_doc_zip
        ).call
        return true
      end

      if @original_material_kind == "google_doc"
        @lesson_material.restore_attributes([ :raw_html_content ])
      else
        # Imported document HTML can only be populated by the ZIP importer.
        @lesson_material.raw_html_content = nil
      end
    end

    return false unless chatbar_token_verified?

    @lesson_material.save
  rescue GoogleDocImportService::ImportError => error
    @lesson_material.errors.add(:google_doc_zip, error.message)
    false
  rescue WebPageImportService::ImportError => error
    @lesson_material.errors.add(:url, error.message)
    false
  rescue ActiveRecord::RecordInvalid
    false
  end

  def pending_chatbar_token_for_retry
    return unless @lesson_material.chatbar? && @lesson_material.will_save_change_to_chatbar_token?
    return if @lesson_material.errors.include?(:chatbar_token)

    token = @lesson_material.chatbar_token
    # A blank retry on a new material already falls back to the lesson token.
    return if token.blank? || (token == @lesson.cbai_token && @lesson_material.new_record?)

    pending_chatbar_token_encryptor.encrypt_and_sign(token, purpose: pending_chatbar_token_purpose, expires_in: 1.hour)
  end

  def read_pending_chatbar_token(value)
    return if value.blank?

    pending_chatbar_token_encryptor.decrypt_and_verify(value.to_s, purpose: pending_chatbar_token_purpose)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  # Bound to this user, lesson and material so a carried token cannot be replayed elsewhere.
  def pending_chatbar_token_purpose
    material_id = @lesson_material&.persisted? ? @lesson_material.id : "new"
    "lesson_material_chatbar_token/#{current_user.id}/#{@lesson.id}/#{material_id}"
  end

  def pending_chatbar_token_encryptor
    key = Rails.application.key_generator.generate_key("lesson_material_pending_chatbar_token", ActiveSupport::MessageEncryptor.key_len)
    ActiveSupport::MessageEncryptor.new(key)
  end

  def chatbar_token_verified?
    return true unless @lesson_material.chatbar? && @lesson_material.will_save_change_to_chatbar_token?
    # Blank tokens are reported by the model's presence validation.
    return true if @lesson_material.chatbar_token.blank?
    # The lesson token was resolved from the ChatBar API when its key was saved.
    return true if @lesson_material.chatbar_token == @lesson.cbai_token

    ChatbarTokenVerifier.verify!(@lesson_material.chatbar_token)
  rescue ChatbarTokenVerifier::Error => error
    @lesson_material.valid?
    @lesson_material.errors.add(:chatbar_token, error.message)
    false
  end
end
