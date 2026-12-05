class AddLessonLayoutToLessons < ActiveRecord::Migration[7.2]
  def change
    add_column :lessons, :lesson_layout, :string, default: "page", null: false
  end
end
