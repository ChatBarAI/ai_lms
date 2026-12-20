class Admin::MarkingQueueController < Admin::BaseController
  include MarkingWorkspace

  def index
    load_marking_queue(Lesson.all)
  end
end
