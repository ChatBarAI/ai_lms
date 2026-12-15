# Builds the locals for shared/_delete_dialog so each Danger zone explains,
# in the viewer's language, what a delete removes or why it is blocked.
#
#   = render "shared/delete_dialog", delete_dialog_for(@course, url: admin_course_path(@course))
module DeleteDialogsHelper
  def delete_dialog_for(record, url:, params: {})
    locals = case record
    when Course then course_delete_dialog(record)
    when Lesson then simple_delete_dialog(:lesson, record.title, Enrollment.active.where(progresses: { lesson_id: record.id }).count)
    when LessonMaterial then simple_delete_dialog(:material, record.title, record.acknowledgements.joins(:enrollment).where(enrollments: { archived_at: nil }).count)
    when Tag then simple_delete_dialog(:tag, record.name)
    when Subject then subject_delete_dialog(record)
    else raise ArgumentError, "no delete dialog for #{record.class}"
    end
    locals.merge(url: url, params: params)
  end

  # A list can contain many questions. Use its grouped counts and a unique dialog per form.
  def question_delete_dialog(question, url:, learners:)
    simple_delete_dialog(:question, question.prompt, learners).merge(
      id: "delete-question-#{question.id}-dialog", url: url
    )
  end

  private

  def delete_dialog_base(key, subtitle)
    {
      id: "delete-#{key}-dialog",
      label: t("delete_dialogs.#{key}.label", **terms),
      subtitle: subtitle
    }
  end

  # learners: how many learners (not archived) lose progress or completion records with this record.
  def simple_delete_dialog(key, subtitle, learners = 0)
    body = t("delete_dialogs.#{key}.body", **terms)
    body = "#{t("delete_dialogs.#{key}.learner_data", **terms, count: learners)}\n\n#{body}" if learners.positive?
    delete_dialog_base(key, subtitle).merge(
      title: t("delete_dialogs.#{key}.title", **terms),
      body: body
    )
  end

  def course_delete_dialog(course)
    base = delete_dialog_base(:course, course.title)
    blockers = course_delete_blockers(course)
    if blockers.any?
      reasons = blockers.map { |reason| "• #{reason}" }.join("\n")
      body = [
        t("delete_dialogs.course.blocked_intro", **terms),
        reasons,
        t("delete_dialogs.course.blocked_hint", **terms)
      ].join("\n")
      base.merge(title: t("delete_dialogs.course.blocked_title", **terms), body: body, blocked: true)
    else
      base.merge(
        title: t("delete_dialogs.course.title", **terms),
        body: t("delete_dialogs.course.body", **terms, url: course_url(course))
      )
    end
  end

  # Mirrors Course's restrict_with_error associations, so the dialog never
  # offers a delete that the model would refuse.
  def course_delete_blockers(course)
    reasons = []
    reasons << t("delete_dialogs.course.blocked_purchases", **terms) if course.purchases.exists?
    reasons << t("delete_dialogs.course.blocked_entitlements", **terms) if course.course_entitlements.exists?
    reasons << t("delete_dialogs.course.blocked_certificates", **terms) if course.certificates.exists?
    dependants = prerequisite_dependant_names(course)
    if dependants.any?
      reasons << t("delete_dialogs.course.blocked_prerequisite", **terms, names: dependants.to_sentence)
    end
    reasons
  end

  # Names only the dependant courses the viewer may read; the rest (e.g. another
  # instructor's drafts) are counted, so their titles don't leak.
  def prerequisite_dependant_names(course)
    dependants = course.unlocks_courses
    names = dependants.accessible_by(current_ability, :read).order(:title).pluck(:title)
    hidden = dependants.count - names.size
    names << t("delete_dialogs.course.hidden_courses", **terms, count: hidden) if hidden.positive?
    names
  end

  def subject_delete_dialog(subject)
    base = delete_dialog_base(:subject, subject.name)
    course_count = subject.courses.count
    if course_count.positive?
      base.merge(
        title: t("delete_dialogs.subject.blocked_title", **terms),
        body: t("delete_dialogs.subject.blocked_body", **terms, count: course_count),
        blocked: true
      )
    else
      base.merge(
        title: t("delete_dialogs.subject.title", **terms),
        body: t("delete_dialogs.subject.body", **terms, url: subject_url(subject))
      )
    end
  end
end
