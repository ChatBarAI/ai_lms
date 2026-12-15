# New lesson materials are no longer "Required before quiz" unless the author turns it on.
# Only the column default changes: existing materials keep their current value.
class ChangeLessonMaterialsRequiredDefaultToFalse < ActiveRecord::Migration[7.2]
  def change
    change_column_default :lesson_materials, :required, from: true, to: false
  end
end
