class AddAiTutorHiddenTabSecondsToSiteSettings < ActiveRecord::Migration[7.2]
  def change
    add_column :site_settings, :ai_tutor_hidden_tab_seconds, :integer
  end
end
