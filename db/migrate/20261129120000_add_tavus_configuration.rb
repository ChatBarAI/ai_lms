class AddTavusConfiguration < ActiveRecord::Migration[7.2]
  def change
    add_column :lessons, :tavus_api_key, :string
    add_column :lessons, :tavus_persona_id, :string
    add_column :lessons, :tavus_replica_id, :string
    add_column :lessons, :tavus_context, :text
  end
end
