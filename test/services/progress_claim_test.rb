require "test_helper"

class ProgressClaimTest < ActiveSupport::TestCase
  setup do
    @user = users(:two)
    @card = flashcards(:network)
    CardProgress.delete_all
    ReviewAttempt.delete_all
  end

  test "moves visitor rows and attempts onto the account" do
    progress = CardProgress.for_owner!("visitor-1", @card)
    progress.update_columns(review_count: 2, difficulty: "good")
    ReviewAttempt.create!(visitor_id: "visitor-1", flashcard: @card, rating: "good")

    result = ProgressClaim.call(user: @user, visitor_id: "visitor-1")

    assert_equal({ progresses: 1, attempts: 1 }, result)
    assert_not CardProgress.exists?(visitor_id: "visitor-1")
    claimed = CardProgress.find_by!(user: @user, flashcard: @card)
    assert_equal 2, claimed.review_count
    assert_equal "good", claimed.difficulty
    assert_equal @user, ReviewAttempt.last.user
    assert_nil ReviewAttempt.last.visitor_id
  end

  test "the account schedule wins when both owners have progress for a card" do
    CardProgress.for_owner!("visitor-1", @card).update_columns(review_count: 1)
    account = CardProgress.for_owner!(@user, @card)
    account.update_columns(review_count: 9, difficulty: "easy")

    assert_equal 0, ProgressClaim.call(user: @user, visitor_id: "visitor-1")[:progresses]

    assert_equal 1, CardProgress.where(flashcard: @card).count
    assert_equal 9, CardProgress.find_by!(user: @user, flashcard: @card).review_count
  end

  test "does nothing without a visitor id" do
    assert_equal({ progresses: 0, attempts: 0 }, ProgressClaim.call(user: @user, visitor_id: nil))
  end
end
