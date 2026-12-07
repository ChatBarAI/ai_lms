# Course-level ratings (GIT-031). Courses choose who gets rated: the course, its lessons, both, or nothing.
# Existing courses keep "lessons" so nothing changes for them; courses created from now on default to "course".
class AddCourseRatings < ActiveRecord::Migration[7.2]
  def change
    add_column :courses, :rating_mode, :string, default: "lessons", null: false
    change_column_default :courses, :rating_mode, from: "lessons", to: "course"

    create_table :course_ratings do |t|
      t.references :user, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true
      t.integer :stars
      t.text :comment
      t.timestamps
    end
    add_index :course_ratings, [ :user_id, :course_id ], unique: true
  end
end
