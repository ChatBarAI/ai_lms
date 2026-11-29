class AddAvatarTutorSettings < ActiveRecord::Migration[7.2]
  def change
    add_column :lessons, :tavus_api_key, :string
    add_column :lessons, :tavus_persona_id, :string
    add_column :lessons, :tavus_replica_id, :string
    add_column :lessons, :tavus_context, :text

    add_column :site_settings, :anam_sdk_version, :string
    add_column :site_settings, :daily_sdk_version, :string
    add_column :site_settings, :ai_tutor_hidden_tab_seconds, :integer
  end
end
