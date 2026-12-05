require "test_helper"

class ProgressAdoptionTest < ActiveSupport::TestCase
  setup do
    @owner = User.order(:created_at, :id).first
    @card = flashcards(:network)
    @card.update_columns(ease: 2.0, success_streak: 4, review_count: 4, difficulty: "good",
                         next_review_at: 3.days.from_now)
    ReviewAttempt.delete_all
    CardProgress.delete_all
    connection = ActiveRecord::Base.connection
    connection.execute("ALTER TABLE review_attempts DROP CONSTRAINT review_attempts_owner_check")
    ReviewAttempt.insert_all!(
      [ { flashcard_id: @card.id, rating: "good", reviewed_at: 1.day.ago } ]
    )
    connection.execute(<<~SQL.squish)
      ALTER TABLE review_attempts ADD CONSTRAINT review_attempts_owner_check
      CHECK (num_nonnulls(user_id, visitor_id) = 1) NOT VALID
    SQL
  end

  test "moves ownerless attempts, seeds the oldest account, resets the shared card" do
    result = ProgressAdoption.call

    assert_equal 1, result[:attempts]
    assert_equal 1, result[:seeded]
    assert_equal 1, result[:reset]
    assert_equal @owner.id, ReviewAttempt.last.user_id

    progress = CardProgress.find_by!(user: @owner, flashcard: @card)
    assert_equal 2.0, progress.ease
    assert_equal 4, progress.success_streak
    assert_equal 4, progress.review_count
    assert_in_delta 3.days.from_now, progress.next_review_at, 1.second

    @card.reload
    assert_equal 2.5, @card.ease
    assert_equal 0, @card.success_streak
    assert_equal 0, @card.review_count
    assert_equal "new", @card.difficulty
  end

  test "is idempotent" do
    ProgressAdoption.call

    assert_equal({ attempts: 0, seeded: 0, reset: 0 }, ProgressAdoption.call)
  end

  test "refuses to run without an account" do
    User.delete_all

    assert_raises(ArgumentError) { ProgressAdoption.call }
  end
end
