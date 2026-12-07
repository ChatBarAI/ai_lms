# A student's rating of a whole course, given once they have completed it (Course#rating_mode "course" or "both").
class CourseRatingsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_course
  before_action :ensure_course_ratings_open!, only: [ :create, :update ]

  def create
    @rating = CourseRating.find_or_initialize_by(user: current_user, course: @course)
    @rating.assign_attributes(rating_params)
    authorize! :create, @rating
    save_and_redirect(@rating, t("ratings.flash.created"))
  end

  def update
    @rating = @course.course_ratings.find_by!(user: current_user)
    authorize! :update, @rating
    @rating.assign_attributes(rating_params)
    save_and_redirect(@rating, t("ratings.flash.updated"))
  end

  def destroy
    rating = @course.course_ratings.find_by!(user: current_user)
    authorize! :destroy, rating
    rating.destroy
    redirect_back_or_to course_path(@course), notice: t("ratings.flash.removed"), status: :see_other
  end

  private

  def set_course
    @course = Course.find_by(slug: params[:course_id]) || Course.find(params[:course_id])
    authorize! :read, @course
  end

  def rating_params
    params.require(:course_rating).permit(:stars, :comment)
  end

  def save_and_redirect(rating, notice)
    if rating.save
      redirect_back_or_to course_path(@course), notice: notice
    else
      redirect_back_or_to course_path(@course), alert: rating.errors.full_messages.to_sentence
    end
  end

  def ensure_course_ratings_open!
    if !@course.course_ratings_on?
      redirect_back_or_to course_path(@course), alert: t("ratings.flash.course_disabled", **helpers.terms)
    elsif !helpers.course_completed?(@course)
      redirect_back_or_to course_path(@course), alert: t("ratings.flash.course_not_completed", **helpers.terms)
    end
  end
end
