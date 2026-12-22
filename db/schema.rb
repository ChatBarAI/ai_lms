# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_20_212000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "action_text_rich_texts", force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ai_model_configurations", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.string "provider", default: "openai", null: false
    t.string "model", default: "gpt-5.6-sol", null: false
    t.text "api_key"
    t.string "base_url", default: "https://api.openai.com/v1", null: false
    t.text "system_prompt"
    t.boolean "enabled", default: true, null: false
    t.integer "context_window_tokens", default: 128000, null: false
    t.decimal "input_cost_cents_per_million_tokens", precision: 12, scale: 6, default: "0.0", null: false
    t.decimal "output_cost_cents_per_million_tokens", precision: 12, scale: 6, default: "0.0", null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "enabled_for_marking", default: false, null: false
    t.text "marking_prompt"
    t.text "last_error"
    t.datetime "last_error_at"
    t.decimal "minimum_marking_confidence", precision: 5, scale: 4
    t.index ["created_by_id"], name: "index_ai_model_configurations_on_created_by_id"
  end

  create_table "certificates", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "course_id", null: false
    t.datetime "issued_at", null: false
    t.string "token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "revoked_at"
    t.index ["course_id"], name: "index_certificates_on_course_id"
    t.index ["token"], name: "index_certificates_on_token", unique: true
    t.index ["user_id", "course_id"], name: "index_certificates_on_user_id_and_course_id", unique: true
    t.index ["user_id"], name: "index_certificates_on_user_id"
  end

  create_table "course_entitlements", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "course_id", null: false
    t.bigint "purchase_id"
    t.bigint "granted_by_id"
    t.string "source", null: false
    t.string "source_reference", null: false
    t.string "status", default: "active", null: false
    t.datetime "starts_at", null: false
    t.datetime "expires_at"
    t.string "reason", null: false
    t.datetime "revoked_at"
    t.datetime "suspended_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_course_entitlements_on_course_id"
    t.index ["granted_by_id"], name: "index_course_entitlements_on_granted_by_id"
    t.index ["purchase_id"], name: "index_course_entitlements_on_purchase_id", unique: true
    t.index ["source", "source_reference"], name: "index_course_entitlements_on_source_and_source_reference", unique: true
    t.index ["user_id", "course_id", "status"], name: "effective_course_grants"
    t.index ["user_id"], name: "index_course_entitlements_on_user_id"
    t.check_constraint "expires_at IS NULL OR expires_at > starts_at", name: "entitlement_time_window"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'suspended'::character varying::text, 'revoked'::character varying::text])", name: "entitlement_status"
  end

  create_table "course_prerequisites", force: :cascade do |t|
    t.bigint "course_id", null: false
    t.bigint "prerequisite_course_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id", "prerequisite_course_id"], name: "index_course_prerequisites_uniqueness", unique: true
    t.index ["course_id"], name: "index_course_prerequisites_on_course_id"
    t.index ["prerequisite_course_id"], name: "index_course_prerequisites_on_prerequisite_course_id"
    t.check_constraint "course_id <> prerequisite_course_id", name: "course_prerequisites_not_self"
  end

  create_table "course_ratings", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "course_id", null: false
    t.integer "stars"
    t.text "comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_course_ratings_on_course_id"
    t.index ["user_id", "course_id"], name: "index_course_ratings_on_user_id_and_course_id", unique: true
    t.index ["user_id"], name: "index_course_ratings_on_user_id"
  end

  create_table "courses", force: :cascade do |t|
    t.bigint "subject_id"
    t.bigint "owner_id", null: false
    t.string "title"
    t.string "slug"
    t.text "description"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "certificate_layout", default: {}, null: false
    t.string "locale", default: "en", null: false
    t.boolean "public_access_enabled", default: false, null: false
    t.integer "learning_order"
    t.string "access_policy", default: "free", null: false
    t.integer "price_minor"
    t.string "price_currency"
    t.boolean "sequential_lessons", default: false, null: false
    t.string "lesson_layout", default: "slides"
    t.string "rating_mode", default: "course", null: false
    t.index ["learning_order"], name: "index_courses_on_learning_order"
    t.index ["owner_id"], name: "index_courses_on_owner_id"
    t.index ["slug"], name: "index_courses_on_slug", unique: true
    t.index ["subject_id"], name: "index_courses_on_subject_id"
    t.check_constraint "access_policy::text = 'free'::text OR price_minor > 0 AND price_currency IS NOT NULL", name: "paid_course_price"
    t.check_constraint "access_policy::text = ANY (ARRAY['free'::character varying::text, 'entitlement_required'::character varying::text])", name: "course_access_policy"
  end

  create_table "enrollments", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "course_id", null: false
    t.integer "role"
    t.datetime "enrolled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "completed_at"
    t.datetime "archived_at"
    t.index ["course_id"], name: "index_enrollments_on_course_id"
    t.index ["user_id", "course_id"], name: "index_enrollments_on_user_id_and_course_id", unique: true
    t.index ["user_id"], name: "index_enrollments_on_user_id"
  end

  create_table "entitlement_events", force: :cascade do |t|
    t.bigint "course_entitlement_id", null: false
    t.bigint "actor_id"
    t.string "source", null: false
    t.string "action", null: false
    t.string "reason", null: false
    t.string "correlation_reference", null: false
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_entitlement_events_on_actor_id"
    t.index ["course_entitlement_id"], name: "index_entitlement_events_on_course_entitlement_id"
  end

  create_table "lesson_material_acknowledgements", force: :cascade do |t|
    t.bigint "lesson_material_id", null: false
    t.bigint "enrollment_id", null: false
    t.datetime "acknowledged_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enrollment_id"], name: "index_lesson_material_acknowledgements_on_enrollment_id"
    t.index ["lesson_material_id", "enrollment_id"], name: "index_lesson_material_acks_on_material_and_enrollment", unique: true
    t.index ["lesson_material_id"], name: "index_lesson_material_acknowledgements_on_lesson_material_id"
  end

  create_table "lesson_materials", force: :cascade do |t|
    t.bigint "lesson_id", null: false
    t.string "title", null: false
    t.integer "kind", default: 0, null: false
    t.integer "position", default: 0, null: false
    t.boolean "required", default: false, null: false
    t.text "raw_html_content"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.boolean "open_by_default", default: false, null: false
    t.bigint "source_material_id"
    t.bigint "copied_by_id"
    t.string "chatbar_token"
    t.text "chatbar_prompt"
    t.string "chatbar_layout", default: "stacked", null: false
    t.index ["copied_by_id"], name: "index_lesson_materials_on_copied_by_id"
    t.index ["lesson_id", "position"], name: "index_lesson_materials_on_lesson_id_and_position"
    t.index ["lesson_id"], name: "index_lesson_materials_on_lesson_id"
    t.index ["source_material_id"], name: "index_lesson_materials_on_source_material_id"
  end

  create_table "lessons", force: :cascade do |t|
    t.bigint "course_id", null: false
    t.string "title"
    t.integer "position"
    t.string "cbai_token"
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "video_url"
    t.string "cbai_api_key"
    t.string "cbai_display_mode"
    t.integer "cbai_id"
    t.integer "pass_mark"
    t.integer "duration_minutes"
    t.string "quiz_layout", default: "scrolling", null: false
    t.boolean "retry_incorrect_only", default: false, null: false
    t.integer "free_text_pass_level", default: 6, null: false
    t.string "synthesia_api_key"
    t.string "ai_tutor_provider"
    t.string "anam_api_key"
    t.string "anam_persona_id"
    t.string "heygen_api_key"
    t.boolean "ratings_enabled", default: true, null: false
    t.string "custom_tutor_embed_url"
    t.string "custom_tutor_embed_type"
    t.text "custom_tutor_embed_script"
    t.string "material_layout", default: "stacked", null: false
    t.jsonb "section_order", default: [], null: false
    t.string "tavus_api_key"
    t.string "tavus_persona_id"
    t.string "tavus_replica_id"
    t.text "tavus_context"
    t.string "lesson_layout", default: "page", null: false
    t.string "free_text_marking_mode"
    t.bigint "marking_ai_model_configuration_id"
    t.index ["cbai_token"], name: "index_lessons_on_cbai_token"
    t.index ["course_id", "position"], name: "index_lessons_on_course_id_and_position"
    t.index ["course_id"], name: "index_lessons_on_course_id"
    t.index ["marking_ai_model_configuration_id"], name: "index_lessons_on_marking_ai_model_config_id"
  end

  create_table "material_design_assets", force: :cascade do |t|
    t.bigint "lesson_material_id", null: false
    t.bigint "created_by_id", null: false
    t.string "name", null: false
    t.text "description"
    t.string "alt_text"
    t.string "role", default: "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_material_design_assets_on_created_by_id"
    t.index ["lesson_material_id"], name: "index_material_design_assets_on_lesson_material_id"
    t.index ["role"], name: "index_material_design_assets_on_role"
  end

  create_table "material_design_revisions", force: :cascade do |t|
    t.bigint "lesson_material_id", null: false
    t.bigint "ai_model_configuration_id", null: false
    t.bigint "created_by_id", null: false
    t.bigint "parent_revision_id"
    t.string "status", default: "queued", null: false
    t.text "request", null: false
    t.text "source_html"
    t.text "generated_html"
    t.text "sanitized_html"
    t.text "error_message"
    t.string "provider_request_id"
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ai_model_configuration_id"], name: "index_material_design_revisions_on_ai_model_configuration_id"
    t.index ["created_by_id"], name: "index_material_design_revisions_on_created_by_id"
    t.index ["lesson_material_id", "created_at"], name: "idx_on_lesson_material_id_created_at_651b1cbdce"
    t.index ["lesson_material_id"], name: "index_material_design_revisions_on_lesson_material_id"
    t.index ["lesson_material_id"], name: "index_one_active_design_revision_per_material", unique: true, where: "((status)::text = ANY (ARRAY[('queued'::character varying)::text, ('generating'::character varying)::text]))"
    t.index ["parent_revision_id"], name: "index_material_design_revisions_on_parent_revision_id"
  end

  create_table "organizations", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "contact_email"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kinde_connection_id"
    t.string "kinde_connection_provider", default: "microsoft"
    t.boolean "sso_auto_enroll", default: true, null: false
    t.boolean "sso_required", default: false, null: false
    t.string "sso_domain"
    t.index ["kinde_connection_id"], name: "index_organizations_on_kinde_connection_id", unique: true, where: "(kinde_connection_id IS NOT NULL)"
    t.index ["name"], name: "index_organizations_on_name"
    t.index ["slug"], name: "index_organizations_on_slug", unique: true
    t.index ["sso_domain"], name: "index_organizations_on_sso_domain", unique: true, where: "(sso_domain IS NOT NULL)"
  end

  create_table "payment_events", force: :cascade do |t|
    t.string "provider_event_id", null: false
    t.string "account_id", null: false
    t.boolean "livemode", null: false
    t.string "event_type", null: false
    t.string "provider_object_id", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.string "error_summary"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "livemode", "provider_event_id"], name: "payment_event_identity", unique: true
    t.index ["state", "updated_at"], name: "index_payment_events_on_state_and_updated_at"
  end

  create_table "progresses", force: :cascade do |t|
    t.bigint "enrollment_id", null: false
    t.bigint "lesson_id", null: false
    t.integer "status"
    t.datetime "completed_at"
    t.decimal "score"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "scoring_submitted_at"
    t.integer "scoring_retry_count", default: 0, null: false
    t.text "scoring_error"
    t.index ["enrollment_id", "lesson_id"], name: "index_progresses_on_enrollment_id_and_lesson_id", unique: true
    t.index ["enrollment_id"], name: "index_progresses_on_enrollment_id"
    t.index ["lesson_id"], name: "index_progresses_on_lesson_id"
  end

  create_table "purchases", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "course_id", null: false
    t.string "provider", default: "stripe", null: false
    t.string "account_id", null: false
    t.boolean "livemode", null: false
    t.string "course_title", null: false
    t.integer "amount_minor", null: false
    t.string "currency", null: false
    t.string "tax_mode", null: false
    t.string "tax_behavior", null: false
    t.string "return_base_url", null: false
    t.string "attempt_key", null: false
    t.jsonb "eligibility", default: {}, null: false
    t.string "checkout_session_id"
    t.string "checkout_url"
    t.datetime "checkout_expires_at"
    t.string "payment_intent_id"
    t.string "payment_state", default: "pending", null: false
    t.string "fulfilment_state", default: "pending", null: false
    t.integer "base_minor"
    t.integer "tax_minor"
    t.integer "total_minor"
    t.integer "refunded_minor", default: 0, null: false
    t.string "exception_reason"
    t.datetime "fulfilled_at"
    t.datetime "reconciled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "livemode", "checkout_session_id"], name: "purchase_session_identity", unique: true
    t.index ["account_id", "livemode", "payment_intent_id"], name: "purchase_payment_identity", unique: true
    t.index ["attempt_key"], name: "index_purchases_on_attempt_key", unique: true
    t.index ["course_id"], name: "index_purchases_on_course_id"
    t.index ["user_id", "course_id"], name: "one_pending_course_purchase", unique: true, where: "((payment_state)::text = 'pending'::text)"
    t.index ["user_id"], name: "index_purchases_on_user_id"
    t.check_constraint "amount_minor > 0 AND refunded_minor >= 0", name: "purchase_amounts"
  end

  create_table "question_answers", force: :cascade do |t|
    t.bigint "enrollment_id", null: false
    t.bigint "question_id", null: false
    t.text "answer_text"
    t.integer "ai_score"
    t.datetime "scored_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "ai_confidence", precision: 5, scale: 4
    t.text "scoring_error"
    t.boolean "manual_review", default: false, null: false
    t.index ["enrollment_id", "question_id"], name: "index_question_answers_on_enrollment_id_and_question_id", unique: true
    t.index ["enrollment_id"], name: "index_question_answers_on_enrollment_id"
    t.index ["question_id"], name: "index_question_answers_on_question_id"
    t.index ["question_id"], name: "index_question_answers_pending_on_question_id", where: "(ai_score IS NULL)"
  end

  create_table "question_generation_tasks", force: :cascade do |t|
    t.bigint "lesson_id", null: false
    t.string "cbai_task_id"
    t.string "status", default: "pending", null: false
    t.text "prompt"
    t.jsonb "task_payload"
    t.jsonb "response_payload"
    t.text "error_message"
    t.string "callback_secret", null: false
    t.integer "questions_created_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["callback_secret"], name: "index_question_generation_tasks_on_callback_secret", unique: true
    t.index ["cbai_task_id"], name: "index_question_generation_tasks_on_cbai_task_id"
    t.index ["lesson_id"], name: "index_question_generation_tasks_on_lesson_id"
  end

  create_table "questions", force: :cascade do |t|
    t.bigint "lesson_id", null: false
    t.text "prompt"
    t.integer "kind"
    t.text "choices"
    t.text "correct_answer"
    t.integer "points"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id"], name: "index_questions_on_lesson_id"
  end

  create_table "quiz_attempts", force: :cascade do |t|
    t.bigint "progress_id", null: false
    t.bigint "enrollment_id", null: false
    t.bigint "lesson_id", null: false
    t.integer "attempt_number", null: false
    t.integer "status", default: 0, null: false
    t.decimal "score", precision: 5, scale: 2
    t.datetime "submitted_at", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["enrollment_id", "lesson_id", "created_at"], name: "index_quiz_attempts_on_enrollment_lesson_created"
    t.index ["enrollment_id"], name: "index_quiz_attempts_on_enrollment_id"
    t.index ["lesson_id"], name: "index_quiz_attempts_on_lesson_id"
    t.index ["progress_id", "attempt_number"], name: "index_quiz_attempts_on_progress_id_and_attempt_number", unique: true
    t.index ["progress_id"], name: "index_quiz_attempts_on_progress_id"
  end

  create_table "ratings", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "lesson_id", null: false
    t.integer "stars"
    t.text "comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lesson_id"], name: "index_ratings_on_lesson_id"
    t.index ["user_id", "lesson_id"], name: "index_ratings_on_user_id_and_lesson_id", unique: true
    t.index ["user_id"], name: "index_ratings_on_user_id"
  end

  create_table "site_icons", force: :cascade do |t|
    t.string "name", null: false
    t.text "svg", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_site_icons_on_name", unique: true
  end

  create_table "site_settings", force: :cascade do |t|
    t.string "brand_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "pass_mark", default: 70, null: false
    t.string "app_url"
    t.string "theme_mode", default: "system", null: false
    t.string "page_bg_light", default: "#f9fafb"
    t.string "page_fg_light", default: "#111827"
    t.string "nav_bg_light", default: "#ffffff"
    t.string "nav_fg_light", default: "#374151"
    t.string "admin_nav_bg_light", default: "#111827"
    t.string "admin_nav_fg_light", default: "#ffffff"
    t.string "page_bg_dark", default: "#111827"
    t.string "page_fg_dark", default: "#f3f4f6"
    t.string "nav_bg_dark", default: "#1f2937"
    t.string "nav_fg_dark", default: "#d1d5db"
    t.string "admin_nav_bg_dark", default: "#030712"
    t.string "admin_nav_fg_dark", default: "#ffffff"
    t.string "btn_primary_bg_light", default: "#4f46e5"
    t.string "btn_primary_fg_light", default: "#ffffff"
    t.string "btn_primary_bg_dark", default: "#6366f1"
    t.string "btn_primary_fg_dark", default: "#ffffff"
    t.string "btn_success_bg_light", default: "#16a34a"
    t.string "btn_success_fg_light", default: "#ffffff"
    t.string "btn_success_bg_dark", default: "#22c55e"
    t.string "btn_success_fg_dark", default: "#ffffff"
    t.string "btn_danger_bg_light", default: "#dc2626"
    t.string "btn_danger_fg_light", default: "#ffffff"
    t.string "btn_danger_bg_dark", default: "#ef4444"
    t.string "btn_danger_fg_dark", default: "#ffffff"
    t.boolean "show_brand_name", default: true, null: false
    t.jsonb "terminology", default: {}, null: false
    t.text "hero_content"
    t.string "hero_content_format", default: "markdown", null: false
    t.boolean "subjects_enabled", default: true, null: false
    t.string "certificate_heading", default: "Certificate of Completion"
    t.string "certificate_body", default: "This certifies that"
    t.string "certificate_signatory_name"
    t.string "certificate_signatory_title"
    t.boolean "invert_logo_on_dark", default: false, null: false
    t.string "card_bg_light", default: "#ffffff"
    t.string "card_bg_dark", default: "#1f2937"
    t.string "redis_url"
    t.boolean "allow_guest_access", default: true, null: false
    t.boolean "self_service_sign_up_enabled", default: false, null: false
    t.boolean "kinde_google_jit_provisioning_enabled", default: false, null: false
    t.boolean "kinde_microsoft_jit_provisioning_enabled", default: true, null: false
    t.boolean "kinde_google_sign_in_enabled", default: true, null: false
    t.boolean "kinde_microsoft_sign_in_enabled", default: true, null: false
    t.string "brand_primary_color", default: "#2563eb"
    t.string "mail_delivery_method"
    t.string "mailer_sender"
    t.string "smtp_address"
    t.integer "smtp_port"
    t.string "smtp_domain"
    t.string "smtp_username"
    t.string "smtp_password"
    t.string "smtp_authentication"
    t.boolean "smtp_enable_starttls_auto"
    t.string "smtp_openssl_verify_mode"
    t.string "sendmail_location"
    t.string "sendmail_arguments"
    t.boolean "smtp_ssl"
    t.boolean "smtp_tls"
    t.boolean "payments_enabled", default: false, null: false
    t.string "payment_currency", default: "eur", null: false
    t.string "payment_tax_mode", default: "unconfigured", null: false
    t.string "payment_tax_behavior", default: "exclusive", null: false
    t.string "payment_terms_url"
    t.string "payment_support_email"
    t.string "payment_seller_name"
    t.boolean "payment_live_ready", default: false, null: false
    t.datetime "payment_recovery_at"
    t.text "stripe_secret_key"
    t.text "stripe_webhook_secret"
    t.text "stripe_account_id"
    t.string "anam_sdk_version"
    t.string "daily_sdk_version"
    t.integer "ai_tutor_hidden_tab_seconds"
    t.string "lead_accent_light", default: "#f59e0b"
    t.string "lead_accent_dark", default: "#f59e0b"
    t.bigint "default_marking_ai_model_configuration_id"
    t.index ["default_marking_ai_model_configuration_id"], name: "index_site_settings_on_default_marking_ai_model_config_id"
  end

  create_table "subjects", force: :cascade do |t|
    t.string "name"
    t.string "slug"
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_subjects_on_slug", unique: true
  end

  create_table "taggings", force: :cascade do |t|
    t.bigint "tag_id", null: false
    t.string "taggable_type", null: false
    t.bigint "taggable_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tag_id", "taggable_type", "taggable_id"], name: "index_taggings_uniqueness", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["taggable_type", "taggable_id"], name: "index_taggings_on_taggable"
  end

  create_table "tags", force: :cascade do |t|
    t.string "name", null: false
    t.string "color", default: "#6366f1", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_tags_on_name", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at"
    t.datetime "last_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.integer "failed_attempts", default: 0, null: false
    t.string "unlock_token"
    t.datetime "locked_at"
    t.string "provider"
    t.string "uid"
    t.string "name"
    t.string "image_url"
    t.integer "role", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "organization_id"
    t.string "locale", default: "en", null: false
    t.string "course_locales", default: ["en", "de"], null: false, array: true
    t.datetime "email_verified_at"
    t.string "time_zone"
    t.string "browser_time_zone"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["organization_id"], name: "index_users_on_organization_id"
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_model_configurations", "users", column: "created_by_id"
  add_foreign_key "certificates", "courses"
  add_foreign_key "certificates", "users"
  add_foreign_key "course_entitlements", "courses"
  add_foreign_key "course_entitlements", "purchases"
  add_foreign_key "course_entitlements", "users"
  add_foreign_key "course_entitlements", "users", column: "granted_by_id"
  add_foreign_key "course_prerequisites", "courses"
  add_foreign_key "course_prerequisites", "courses", column: "prerequisite_course_id"
  add_foreign_key "course_ratings", "courses"
  add_foreign_key "course_ratings", "users"
  add_foreign_key "courses", "subjects"
  add_foreign_key "courses", "users", column: "owner_id"
  add_foreign_key "enrollments", "courses"
  add_foreign_key "enrollments", "users"
  add_foreign_key "entitlement_events", "course_entitlements"
  add_foreign_key "entitlement_events", "users", column: "actor_id"
  add_foreign_key "lesson_material_acknowledgements", "enrollments"
  add_foreign_key "lesson_material_acknowledgements", "lesson_materials"
  add_foreign_key "lesson_materials", "lesson_materials", column: "source_material_id", on_delete: :nullify
  add_foreign_key "lesson_materials", "lessons"
  add_foreign_key "lesson_materials", "users", column: "copied_by_id", on_delete: :nullify
  add_foreign_key "lessons", "ai_model_configurations", column: "marking_ai_model_configuration_id", on_delete: :nullify
  add_foreign_key "lessons", "courses"
  add_foreign_key "material_design_assets", "lesson_materials"
  add_foreign_key "material_design_assets", "users", column: "created_by_id"
  add_foreign_key "material_design_revisions", "ai_model_configurations"
  add_foreign_key "material_design_revisions", "lesson_materials"
  add_foreign_key "material_design_revisions", "material_design_revisions", column: "parent_revision_id"
  add_foreign_key "material_design_revisions", "users", column: "created_by_id"
  add_foreign_key "progresses", "enrollments"
  add_foreign_key "progresses", "lessons"
  add_foreign_key "purchases", "courses"
  add_foreign_key "purchases", "users"
  add_foreign_key "question_answers", "enrollments"
  add_foreign_key "question_answers", "questions"
  add_foreign_key "question_generation_tasks", "lessons"
  add_foreign_key "questions", "lessons"
  add_foreign_key "quiz_attempts", "enrollments"
  add_foreign_key "quiz_attempts", "lessons"
  add_foreign_key "quiz_attempts", "progresses"
  add_foreign_key "ratings", "lessons"
  add_foreign_key "ratings", "users"
  add_foreign_key "site_settings", "ai_model_configurations", column: "default_marking_ai_model_configuration_id", on_delete: :nullify
  add_foreign_key "taggings", "tags"
  add_foreign_key "users", "organizations"
end
