class AddAiModelFreeTextMarking < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_model_configurations, :enabled_for_marking, :boolean, default: false, null: false
    add_column :ai_model_configurations, :marking_prompt, :text
    add_column :ai_model_configurations, :last_error, :text
    add_column :ai_model_configurations, :last_error_at, :datetime
    add_column :ai_model_configurations, :minimum_marking_confidence, :decimal, precision: 5, scale: 4

    add_reference :site_settings, :default_marking_ai_model_configuration,
                  foreign_key: { to_table: :ai_model_configurations, on_delete: :nullify },
                  index: { name: "index_site_settings_on_default_marking_ai_model_config_id" }

    add_column :lessons, :free_text_marking_mode, :string
    add_reference :lessons, :marking_ai_model_configuration,
                  foreign_key: { to_table: :ai_model_configurations, on_delete: :nullify },
                  index: { name: "index_lessons_on_marking_ai_model_config_id" }

    add_column :question_answers, :ai_confidence, :decimal, precision: 5, scale: 4
    add_column :question_answers, :scoring_error, :text
    add_column :question_answers, :manual_review, :boolean, null: false, default: false
    add_column :progresses, :scoring_error, :text

    reversible do |dir|
      dir.up do
        execute <<~SQL.squish
          UPDATE lessons
          SET free_text_marking_mode = 'chatbar'
          WHERE free_text_marking_mode IS NULL
            AND COALESCE(TRIM(cbai_api_key), '') <> ''
        SQL
      end
    end
  end
end
