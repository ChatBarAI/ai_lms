class CreateSiteIcons < ActiveRecord::Migration[7.2]
  def change
    create_table :site_icons do |t|
      t.string :name, null: false
      t.text :svg, null: false
      t.timestamps
    end
    add_index :site_icons, :name, unique: true
  end
end
