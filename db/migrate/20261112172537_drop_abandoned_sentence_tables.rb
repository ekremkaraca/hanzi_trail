# The sentence feature was abandoned before it shipped: no model, controller,
# view, route, job, fixture or seed references these four tables, and no
# migration ever created them (they only ever existed in a schema dump). They
# are pure schema drift. Drop them so db:migrate and db:schema:load agree.
#
# Drop order is children-before-parents to respect the foreign keys. Each
# drop_table carries if_exists (a fresh db:migrate never created these) plus a
# block describing the table, which keeps the migration reversible: rolling
# back recreates the (empty) tables. The row data was backed up out-of-band
# before running this (tmp/sentence_tables_backup_*.sql, gitignored).
class DropAbandonedSentenceTables < ActiveRecord::Migration[8.1]
  def change
    drop_table :user_sentence_states, if_exists: true do |t|
      t.bigint "user_id", null: false
      t.bigint "sentence_id", null: false
      t.jsonb "revealed_mask", default: []
      t.integer "review_count", default: 0, null: false
      t.integer "lapse_count", default: 0, null: false
      t.float "ease_factor", default: 2.5
      t.integer "interval_days", default: 0
      t.datetime "next_review_at"
      t.datetime "last_reviewed_at"
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["next_review_at"], name: "index_user_sentence_states_on_next_review_at"
      t.index ["sentence_id"], name: "index_user_sentence_states_on_sentence_id"
      t.index %w[user_id sentence_id], name: "index_user_sentence_states_on_user_id_and_sentence_id", unique: true
      t.index ["user_id"], name: "index_user_sentence_states_on_user_id"
    end

    drop_table :sentence_word_translations, if_exists: true do |t|
      t.bigint "sentence_id", null: false
      t.bigint "sentence_token_id"
      t.string "word_form", null: false
      t.string "gloss", null: false
      t.integer "rank", default: 0
      t.jsonb "metadata", default: {}
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index %w[sentence_id word_form], name: "index_sentence_word_translations_on_sentence_id_and_word_form"
      t.index ["sentence_id"], name: "index_sentence_word_translations_on_sentence_id"
      t.index ["sentence_token_id"], name: "index_sentence_word_translations_on_sentence_token_id"
      t.index ["word_form"], name: "index_sentence_word_translations_on_word_form"
    end

    drop_table :sentence_tokens, if_exists: true do |t|
      t.bigint "sentence_id", null: false
      t.integer "position", null: false
      t.string "token", null: false
      t.boolean "is_punctuation", default: false, null: false
      t.integer "letters_count"
      t.boolean "visible_default", default: true, null: false
      t.string "lemma"
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index %w[sentence_id position], name: "index_sentence_tokens_on_sentence_id_and_position", unique: true
      t.index ["sentence_id"], name: "index_sentence_tokens_on_sentence_id"
      t.index ["token"], name: "index_sentence_tokens_on_token"
    end

    drop_table :sentences, if_exists: true do |t|
      t.string "external_id"
      t.string "source", default: "curated", null: false
      t.string "language", default: "de", null: false
      t.text "phrase", null: false
      t.text "translation_sentence"
      t.text "translation_gloss"
      t.text "audio_url"
      t.integer "audio_duration_ms"
      t.integer "position"
      t.string "difficulty_level"
      t.boolean "is_favorite", default: false, null: false
      t.jsonb "grammar_tips", default: {}
      t.text "grammar_table_html"
      t.jsonb "metadata", default: {}
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["external_id"], name: "index_sentences_on_external_id"
      t.index ["position"], name: "index_sentences_on_position"
      t.index %w[source language], name: "index_sentences_on_source_and_language"
    end
  end
end
