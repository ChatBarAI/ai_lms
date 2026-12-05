# The Navigator page: browse subjects, courses, lessons and what is inside
# each lesson in one place, starting from the viewer's own place.
class NavigatorController < ApplicationController
  before_action :authenticate_user!, unless: -> { SiteSetting.current.allow_guest_access? }

  def show
    @navigator = Navigator.new(current_user, locks: method(:locked_lessons_for_viewer),
                                            subjects_enabled: SiteSetting.current.subjects_enabled?,
                                            course_param: params[:course], lesson_param: params[:lesson])
  end
end
