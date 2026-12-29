class ApplicationController < ActionController::Base
  include LessonGating

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  around_action :switch_time_zone
  around_action :switch_locale
  before_action :refresh_terminology
  before_action :refresh_mailer_configuration
  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :enforce_sso_requirement
  after_action :prevent_private_response_caching

  helper_method :pending_marking_summary

  rescue_from CanCan::AccessDenied do |exception|
    respond_to do |format|
      format.html do
        if user_signed_in?
          redirect_to root_path, alert: exception.message
        else
          # Like Devise's authenticate_user!: ask a guest to sign in, then bring them back.
          store_location_for(:user, guest_return_path) if request.get?
          # rescue_from runs outside switch_locale, so the locale is passed in.
          redirect_to new_user_session_path, alert: t("devise.failure.unauthenticated", locale: current_locale)
        end
      end
      format.json { render json: { error: exception.message }, status: :forbidden }
    end
  end

  protected

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up, keys: [ :name ])
    devise_parameter_sanitizer.permit(:account_update, keys: [ :name ])
  end

  def after_sign_in_path_for(resource)
    stored_location_for(resource) ||
      (resource.respond_to?(:admin?) && resource.admin? ? admin_root_path : super)
  end

  # Where a guest who was denied this page lands after signing in. A paid module's lessons and
  # materials would deny a new user again; the module page shows how to get access.
  def guest_return_path
    @course&.paid? ? course_path(@course) : request.fullpath
  end

  # Free-text answers waiting for the signed-in instructor/admin to mark by
  # hand (AI-marked lessons are excluded: they need no action). Returns
  # { answers:, lessons: } or nil when there is nothing to do.
  def pending_marking_summary
    return @pending_marking_summary if defined?(@pending_marking_summary)

    @pending_marking_summary = nil
    return unless user_signed_in? && (current_user.instructor? || current_user.admin?)

    lesson_ids = Lesson.accessible_by(current_ability, :report).select(:id)
    answers, lessons = QuestionAnswer.awaiting_human
      .where(questions: { lesson_id: lesson_ids })
      .pick(Arel.sql("COUNT(*)"), Arel.sql("COUNT(DISTINCT questions.lesson_id)"))
    @pending_marking_summary = { answers: answers, lessons: lessons } if answers.to_i.positive?
  end

  private

  # Enforce the authentication of this session, not the account provider field.
  def enforce_sso_requirement
    return unless user_signed_in?
    return if current_user.admin?
    return if devise_controller? && controller_name == "sessions" && action_name == "destroy"
    return if kinde_auth_request?

    org = current_user.organization
    return unless org&.sso_required?
    return if SsoSessionPolicy.allowed?(current_user, session)

    sign_out current_user
    app_url = SiteSetting.current.app_url.presence || "#{request.scheme}://#{request.host_with_port}"
    redirect_to org.sso_login_url(app_url),
                allow_other_host: true,
                alert: "#{org.name} requires sign-in via your organisation's single sign-on. Please use the link below."
  end

  # Returns true for requests handled by KindeAuthController or the WorkOS
  # auth controller so we never intercept mid-SSO-flow redirects.
  def kinde_auth_request?
    controller_name == "kinde_auth" || controller_name == "workos_auth"
  end

  def prevent_private_response_caching
    response.headers["Cache-Control"] = "private, no-store" if user_signed_in?
  end

  def refresh_terminology
    TerminologyApplier.ensure_fresh!
  end

  def refresh_mailer_configuration
    MailerConfiguration.ensure_fresh!
  end

  # Scope the zone to this request; never leak one user's zone to another.
  def switch_time_zone(&action)
    zone = current_user&.effective_time_zone || "UTC"
    # A form may predate a browser-zone change in this or another tab. Interpret
    # its wall-clock inputs using the zone in which the form was rendered.
    form_zone = params[:form_time_zone]
    if !request.get? && current_user && form_zone.is_a?(String) && TZInfo::Timezone.all_identifiers.include?(form_zone)
      zone = form_zone
    end
    Time.use_zone(zone, &action)
  end

  def switch_locale(&action)
    I18n.with_locale(current_locale, &action)
  end

  def current_locale
    locale_for(current_user)
  end

  # Signed-in users get their profile language; visitors get their browser's.
  # Pass the user explicitly when their language has just changed, so a flash
  # set in this request is already in the language of the next page.
  def locale_for(user)
    locale = user&.locale.presence
    return locale.to_sym if I18n.available_locales.map(&:to_s).include?(locale)

    browser_locale || I18n.default_locale
  end

  # Picks the highest-weighted supported language from Accept-Language,
  # matching on the primary tag so "de-AT" selects :de.
  def browser_locale
    available = I18n.available_locales.map(&:to_s)
    request.headers["Accept-Language"].to_s.split(",").filter_map do |entry|
      tag, *params = entry.strip.split(";")
      quality = params.find { |param| param.strip.start_with?("q=") }&.strip&.delete_prefix("q=")
      weight = quality ? quality.to_f : 1.0
      primary = tag.to_s.strip.downcase.split("-").first
      [ primary, weight ] if weight.positive? && available.include?(primary)
    end.max_by { |(_, weight)| weight }&.first&.to_sym
  end
end
