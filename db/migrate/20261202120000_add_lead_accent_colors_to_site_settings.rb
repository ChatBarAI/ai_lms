class AddLeadAccentColorsToSiteSettings < ActiveRecord::Migration[7.2]
  def change
    add_column :site_settings, :lead_accent_light, :string, default: "#f59e0b"
    add_column :site_settings, :lead_accent_dark, :string, default: "#f59e0b"
  end
end
