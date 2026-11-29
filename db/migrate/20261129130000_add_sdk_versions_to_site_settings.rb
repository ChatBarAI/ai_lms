class AddSdkVersionsToSiteSettings < ActiveRecord::Migration[7.2]
  def change
    add_column :site_settings, :anam_sdk_version, :string
    add_column :site_settings, :daily_sdk_version, :string
  end
end
