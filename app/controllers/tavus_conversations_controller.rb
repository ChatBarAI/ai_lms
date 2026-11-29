class TavusConversationsController < ApplicationController
  before_action :set_lesson
  before_action :enforce_lesson_order, only: :create

  def create
    unless @lesson.tavus_enabled?
      render json: { error: "Avatar configuration is missing." }, status: :unprocessable_entity
      return
    end

    conversation = client.create_conversation(
      persona_id: @lesson.tavus_persona_id,
      replica_id: @lesson.tavus_replica_id,
      # Only what the instructor wrote for the tutor; titles are not instructions.
      context: @lesson.tavus_context.presence,
      name: @lesson.title
    )
    session[:tavus_viewer_id] ||= SecureRandom.hex(16)
    close_token = verifier.generate(conversation.fetch("conversation_id"), purpose: token_purpose, expires_in: 1.hour)
    # Use the account name for Daily's participant label; never fall back to email.
    participant_name = current_user ? current_user.name.to_s.strip.presence || "Learner" : "Guest"
    render json: conversation.merge(close_token: close_token, participant_name: participant_name)
  rescue TavusClient::Error => error
    Rails.logger.warn("[ai-lms] Tavus conversation could not start: #{error.message}")
    render json: { error: "Could not start avatar. Please try again." }, status: :bad_gateway
  end

  def destroy
    conversation_id = verifier.verified(params[:close_token].to_s, purpose: token_purpose)
    unless conversation_id && session[:tavus_viewer_id].present?
      head :forbidden
      return
    end

    client.end_conversation(conversation_id)
    head :no_content
  rescue TavusClient::Error => error
    Rails.logger.warn("[ai-lms] Tavus conversation could not end: #{error.message}")
    render json: { error: "Could not end the avatar conversation. Please try again." }, status: :bad_gateway
  end

  private

  def set_lesson
    response.headers["Cache-Control"] = "private, no-store"
    @course = Course.find_by(slug: params[:course_id]) || Course.find(params[:course_id])
    @lesson = @course.lessons.find(params[:lesson_id])
    authorize! :read, @lesson
    raise ActiveRecord::RecordNotFound unless @lesson.tavus_selected?
  end

  def client
    @client ||= TavusClient.new(api_key: @lesson.tavus_api_key)
  end

  def verifier
    Rails.application.message_verifier("tavus_conversation")
  end

  # A learner may only close a conversation started by this browser for this lesson.
  def token_purpose
    "tavus/#{session[:tavus_viewer_id]}/#{current_user&.id}/#{@lesson.id}"
  end
end
