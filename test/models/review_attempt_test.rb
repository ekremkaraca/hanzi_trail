require "test_helper"

class ReviewAttemptTest < ActiveSupport::TestCase
  test "valid with flashcard and rating" do
    attempt = ReviewAttempt.new(user: users(:one),
                                flashcard: flashcards(:network),
                                rating: "good")

    assert attempt.valid?, attempt.errors.full_messages.to_sentence
    assert attempt.reviewed_at.present?
  end

  test "requires valid rating" do
    attempt = ReviewAttempt.new(user: users(:one),
                                flashcard: flashcards(:network),
                                rating: "perfect")

    assert_not attempt.valid?
    assert_includes attempt.errors[:rating], "is not included in the list"
  end

  test "today returns attempts reviewed today" do
    today_attempt = review_attempts(:one)
    old_attempt = ReviewAttempt.create!(user: users(:one),
                                        flashcard: flashcards(:network),
                                        rating: "good",
                                        reviewed_at: 2.days.ago)

    assert_includes ReviewAttempt.today, today_attempt
    assert_not_includes ReviewAttempt.today, old_attempt
  end

  test "recent scope orders by reviewed_at descending" do
    old = ReviewAttempt.create!(user: users(:one), flashcard: flashcards(:network), rating: "good", reviewed_at: 2.days.ago)
    recent = ReviewAttempt.create!(user: users(:one), flashcard: flashcards(:network), rating: "good", reviewed_at: 1.hour.ago)

    assert_equal [ review_attempts(:one), recent, old ], ReviewAttempt.recent.to_a
  end

  test "by_rating scope filters by rating" do
    good = review_attempts(:one)
    hard = ReviewAttempt.create!(user: users(:one), flashcard: flashcards(:network), rating: "hard")

    assert_includes ReviewAttempt.by_rating("good"), good
    assert_not_includes ReviewAttempt.by_rating("good"), hard
  end

  test "requires a flashcard association" do
    attempt = ReviewAttempt.new(user: users(:one), rating: "good")

    assert_not attempt.valid?
    assert_includes attempt.errors[:flashcard], "must exist"
  end

  test "sets reviewed_at before validation on create" do
    attempt = ReviewAttempt.create!(user: users(:one), flashcard: flashcards(:network), rating: "good")

    assert attempt.reviewed_at.present?
  end

  test "destroying flashcard destroys its review attempts" do
    attempt = review_attempts(:one)

    flashcards(:network).destroy

    assert_raises(ActiveRecord::RecordNotFound) { attempt.reload }
  end
end

class ReviewAttemptOwnershipTest < ActiveSupport::TestCase
  test "belongs to a user without a visitor id" do
    attempt = ReviewAttempt.new(user: users(:one), flashcard: flashcards(:network), rating: "good")

    assert attempt.valid?, attempt.errors.full_messages.to_sentence
  end

  test "belongs to a visitor without a user" do
    attempt = ReviewAttempt.new(visitor_id: "visitor-abc", flashcard: flashcards(:network), rating: "good")

    assert attempt.valid?, attempt.errors.full_messages.to_sentence
  end

  test "rejects two owners" do
    attempt = ReviewAttempt.new(user: users(:one), visitor_id: "visitor-abc", flashcard: flashcards(:network), rating: "good")

    assert_not attempt.valid?
  end
end
