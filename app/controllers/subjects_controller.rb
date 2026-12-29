class SubjectsController < ApplicationController
  def index
    @subjects = Subject.order(:name)
    # Same rule as /courses, so the card count matches what the visitor can open.
    @course_counts = Course.catalog_visible_to(current_user).group(:subject_id).count
  end

  def show
    @subject = Subject.find_by!(slug: params[:id]) rescue Subject.find(params[:id])
    @courses = @subject.courses.merge(Course.catalog_visible_to(current_user)).includes(:tags).order(published_at: :desc)
  end
end
