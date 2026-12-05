# Course-wide lesson layout. Existing courses keep nil ("each lesson chooses") so nothing changes
# for them; only courses created from now on default to the slides layout.
class AddLessonLayoutToCourses < ActiveRecord::Migration[7.2]
  def change
    add_column :courses, :lesson_layout, :string
    change_column_default :courses, :lesson_layout, from: nil, to: "slides"
  end
end
