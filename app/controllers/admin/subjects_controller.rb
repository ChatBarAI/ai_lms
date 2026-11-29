class Admin::SubjectsController < Admin::BaseController
  before_action :set_subject, only: [ :show, :edit, :update, :destroy ]

  def index
    @subjects = Subject.order(:name)
  end

  def show
  end

  def new
    @subject = Subject.new
  end

  def create
    @subject = Subject.new(subject_params.merge(params.require(:subject).permit(:slug)))
    if @subject.save
      redirect_to admin_subjects_path, notice: "Subject created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @subject.update(subject_params)
      redirect_to admin_subjects_path, notice: "Subject updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    unless @subject.destroy
      return redirect_to edit_admin_subject_path(@subject), alert: @subject.errors.full_messages.to_sentence, status: :see_other
    end
    redirect_to admin_subjects_path, notice: "Subject deleted.", status: :see_other
  end

  private

  def set_subject
    @subject = Subject.find_by(slug: params[:id]) || Subject.find(params[:id])
  end

  def subject_params
    # The slug can only be set on create (see #create); it is part of public URLs.
    params.require(:subject).permit(:name, :description)
  end
end
