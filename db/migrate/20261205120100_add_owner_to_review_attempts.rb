class AddOwnerToReviewAttempts < ActiveRecord::Migration[8.1]
  # Attempts gain the same owner pair as progress rows. The constraint is
  # added NOT VALID: historical rows predate ownership and stay NULL/NULL
  # (they are adopted by progress:adopt_legacy). New writes are checked
  # immediately, so no ownerless attempt can slip in after this deploy;
  # the adoption task validates the constraint once the backlog is owned.
  def up
    add_reference :review_attempts, :user, null: true, foreign_key: true
    add_column :review_attempts, :visitor_id, :string

    add_check_constraint :review_attempts,
                         "num_nonnulls(user_id, visitor_id) = 1",
                         name: "review_attempts_owner_check",
                         validate: false

    add_index :review_attempts, %i[user_id reviewed_at],
              name: "index_review_attempts_on_user_and_reviewed_at"
    add_index :review_attempts, %i[visitor_id reviewed_at],
              name: "index_review_attempts_on_visitor_and_reviewed_at"
  end

  def down
    remove_check_constraint :review_attempts, name: "review_attempts_owner_check"
    remove_index :review_attempts, name: "index_review_attempts_on_visitor_and_reviewed_at"
    remove_index :review_attempts, name: "index_review_attempts_on_user_and_reviewed_at"
    remove_column :review_attempts, :visitor_id
    remove_reference :review_attempts, :user, foreign_key: true
  end
end
