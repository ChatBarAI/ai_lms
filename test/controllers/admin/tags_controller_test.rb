require "test_helper"

class Admin::TagsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @tag = Tag.create!(name: "Leadership", color: "#3b82f6")
    sign_in users(:admin)
  end

  test "index shows an Edit pill and no Delete button" do
    get admin_tags_path
    assert_response :success
    assert_select "a.rounded-full[href=?]", edit_admin_tag_path(@tag), text: "Edit"
    assert_select "form[action=?]", admin_tag_path(@tag), count: 0
  end

  test "edit page has a Danger zone with a Delete button" do
    get edit_admin_tag_path(@tag)
    assert_response :success
    assert_select "#tag-danger-zone h2", text: "Danger zone"
    assert_select "#tag-danger-zone button[data-status-modal-dialog-id-value=delete-tag-dialog]", text: "Delete tag"
    assert_select "#delete-tag-dialog" do
      assert_select "h3", text: "Delete this tag?"
      assert_select "p", text: "Leadership"
      assert_select "[data-delete-dialog-body]", text: /removed from every course and lesson/
      assert_select "form[action=?] input[name=_method][value=delete]", admin_tag_path(@tag)
    end
  end

  test "delete dialog is translated into German" do
    users(:admin).update!(locale: "de")

    get edit_admin_tag_path(@tag)
    assert_response :success
    assert_select "#tag-danger-zone h2", text: "Gefahrenbereich"
    assert_select "#delete-tag-dialog" do
      assert_select "h3", text: "Diesen Tag löschen?"
      assert_select "[data-delete-dialog-body]", text: /Kurse und Lektionen.*nicht rückgängig/
      assert_select "button", text: "Abbrechen"
    end
  end

  test "deleting a tag returns to the tag list" do
    assert_difference -> { Tag.count }, -1 do
      delete admin_tag_path(@tag)
    end
    assert_redirected_to admin_tags_path
  end
end
