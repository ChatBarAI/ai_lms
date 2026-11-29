require "test_helper"

class Admin::SubjectsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in users(:admin) }

  test "index shows Edit but no Delete button" do
    get admin_subjects_path
    assert_response :success
    assert_select "a[href=?]", edit_admin_subject_path(subjects(:math)), text: "Edit"
    assert_select "tbody form input[name=_method][value=delete]", 0
  end

  test "Danger zone opens a styled dialog that explains why a subject with courses can't be deleted" do
    subject = subjects(:math)
    get edit_admin_subject_path(subject)
    assert_response :success
    assert_select "#subject-danger-zone h2", text: "Danger zone"
    assert_select "#subject-danger-zone button[data-status-modal-dialog-id-value=delete-subject-dialog]", text: "Delete subject"
    assert_select "#delete-subject-dialog[role=dialog]" do
      assert_select "h3", text: "This subject can't be deleted yet"
      assert_select "p", text: /still has 2 courses/
      assert_select "form[action=?]", admin_subject_path(subject), count: 0
    end
  end

  test "Danger zone dialog for an empty subject warns about broken links and confirms the delete" do
    subject = Subject.create!(name: "Empty subject")
    get edit_admin_subject_path(subject)
    assert_response :success
    assert_select "#delete-subject-dialog" do
      assert_select "h3", text: "Delete this subject?"
      assert_select "p", text: /#{Regexp.escape(subject_url(subject))} will stop working. This cannot be undone/
      assert_select "form[action=?] input[name=_method][value=delete]", admin_subject_path(subject)
      assert_select "button", text: "Cancel"
    end
  end

  test "deleting an empty subject returns to the subject list" do
    subject = Subject.create!(name: "Empty subject")
    assert_difference -> { Subject.count }, -1 do
      delete admin_subject_path(subject)
    end
    assert_redirected_to admin_subjects_path
    assert_equal "Subject deleted.", flash[:notice]
  end

  [ :instructor, :student ].each do |role|
    test "#{role} cannot delete a subject" do
      subject = Subject.create!(name: "Empty subject")
      sign_out :user
      sign_in users(role)

      assert_no_difference -> { Subject.count } do
        delete admin_subject_path(subject)
      end
      assert_redirected_to root_path
    end
  end

  test "a guest cannot delete a subject" do
    subject = Subject.create!(name: "Empty subject")
    sign_out :user

    assert_no_difference -> { Subject.count } do
      delete admin_subject_path(subject)
    end
    assert_redirected_to new_user_session_path
  end

  test "a subject with courses is not deleted and the admin returns to its edit page" do
    subject = subjects(:math)
    assert_no_difference -> { Subject.count } do
      delete admin_subject_path(subject)
    end
    assert_redirected_to edit_admin_subject_path(subject)
    assert flash[:alert].present?
    assert_nil flash[:notice]
  end

  test "slug can be set when creating a subject" do
    get new_admin_subject_path
    assert_select "input[name='subject[slug]']", 1

    post admin_subjects_path, params: { subject: { name: "Negotiation", slug: "negotiation-skills" } }
    assert_redirected_to admin_subjects_path
    assert Subject.exists?(slug: "negotiation-skills")
  end

  test "slug is read-only on the edit page and ignored on update" do
    subject = subjects(:math)
    original_slug = subject.slug

    get edit_admin_subject_path(subject)
    assert_response :success
    assert_select "input[name='subject[slug]']", 0
    assert_select "#subject-slug[title*=?]", "can't be changed", text: original_slug

    patch admin_subject_path(subject), params: { subject: { name: "Mathematics", slug: "changed-slug" } }
    assert_redirected_to admin_subjects_path
    subject.reload
    assert_equal "Mathematics", subject.name
    assert_equal original_slug, subject.slug
  end

  test "blocked subject dialog is translated into German" do
    users(:admin).update!(locale: "de")

    get edit_admin_subject_path(subjects(:math))
    assert_response :success
    assert_select "#delete-subject-dialog" do
      assert_select "h3", text: "Dieses Fach kann noch nicht gelöscht werden"
      assert_select "[data-delete-dialog-body]", text: "Dieses Fach hat noch 2 Kurse. Verschieben Sie sie in ein anderes Fach oder löschen Sie sie zuerst."
      assert_select "button", text: "OK"
    end
  end
end
