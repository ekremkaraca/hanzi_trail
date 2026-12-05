class CreateCardProgresses < ActiveRecord::Migration[8.1]
  # One row per (owner, card). The owner is either a registered user or an
  # anonymous visitor identified by the signed review cookie; the check
  # constraint and the two partial unique indexes make "exactly one owner"
  # a database invariant, not a model convention. Cards keep their SRS
  # columns as seed defaults only once PR 2 lands.
  def up
    create_table :card_progresses do |t|
      t.references :flashcard, null: false, foreign_key: true
      t.references :user, null: true, foreign_key: true
      t.string :visitor_id

      t.float :ease, default: 2.5, null: false
      t.integer :success_streak, default: 0, null: false
      t.integer :review_count, default: 0, null: false
      t.string :difficulty, default: "new", null: false
      t.datetime :next_review_at, null: false
      t.datetime :last_reviewed_at
      t.datetime :expires_at

      t.timestamps
    end

    add_check_constraint :card_progresses,
                         "num_nonnulls(user_id, visitor_id) = 1",
                         name: "card_progresses_owner_check"
    add_check_constraint :card_progresses,
                         "ease >= 1.3 AND ease <= 2.5",
                         name: "card_progresses_ease_range"
    add_check_constraint :card_progresses,
                         "success_streak >= 0",
                         name: "card_progresses_success_streak_non_negative"
    add_check_constraint :card_progresses,
                         "review_count >= 0",
                         name: "card_progresses_review_count_check"
    add_check_constraint :card_progresses,
                         "difficulty IN ('new', 'again', 'hard', 'good', 'easy')",
                         name: "card_progresses_difficulty_check"

    add_index :card_progresses, %i[flashcard_id user_id],
              unique: true, where: "user_id IS NOT NULL",
              name: "index_card_progresses_on_flashcard_and_user"
    add_index :card_progresses, %i[flashcard_id visitor_id],
              unique: true, where: "visitor_id IS NOT NULL",
              name: "index_card_progresses_on_flashcard_and_visitor"
    # Purge scans anonymous rows by expiry; user rows have NULL and drop out.
    add_index :card_progresses, %i[visitor_id expires_at],
              name: "index_card_progresses_on_visitor_and_expires_at"
  end

  def down
    drop_table :card_progresses
  end
end
