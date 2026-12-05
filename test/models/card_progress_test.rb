require "test_helper"

class CardProgressTest < ActiveSupport::TestCase
  test "for_owner! seeds from the card and is idempotent" do
    card = flashcards(:network)
    card.update_columns(ease: 2.1, success_streak: 3, review_count: 4)

    progress = CardProgress.for_owner!(users(:one), card)

    assert_equal 2.1, progress.ease
    assert_equal 3, progress.success_streak
    assert_equal 4, progress.review_count
    assert_equal users(:one).id, progress.user_id
    assert_nil progress.visitor_id

    assert_no_difference("CardProgress.count") do
      assert_equal progress, CardProgress.for_owner!(users(:one), card)
    end
  end

  test "owners keep independent progress for the same card" do
    card = flashcards(:network)

    first = CardProgress.for_owner!(users(:one), card)
    second = CardProgress.for_owner!(users(:two), card)
    visitor = CardProgress.for_owner!("visitor-abc", card)

    first.update_columns(success_streak: 9)

    assert_not_equal first.id, second.id
    assert_equal 0, second.reload.success_streak
    assert_equal "visitor-abc", visitor.visitor_id
    assert_nil visitor.user_id
  end

  test "requires exactly one owner" do
    both = CardProgress.new(flashcard: flashcards(:network), user: users(:one), visitor_id: "v", next_review_at: Time.current)
    neither = CardProgress.new(flashcard: flashcards(:network), next_review_at: Time.current)

    assert_not both.valid?
    assert_not neither.valid?
  end

  test "active hides expired visitor rows and keeps user rows" do
    card = flashcards(:network)
    visitor = CardProgress.for_owner!("visitor-abc", card)
    visitor.update_columns(expires_at: 1.minute.ago)
    owner = CardProgress.for_owner!(users(:one), card)

    assert_not_includes CardProgress.active, visitor
    assert_includes CardProgress.active, owner
    assert_includes CardProgress.expired, visitor
    assert_not_includes CardProgress.expired, owner
  end

  test "a lapsed visitor row is still found by for_owner! instead of colliding" do
    card = flashcards(:network)
    progress = CardProgress.for_owner!("visitor-abc", card)
    progress.update_columns(expires_at: 1.minute.ago)

    assert_equal progress, CardProgress.for_owner!("visitor-abc", card)
  end
end

class ProgressPurgeTest < ActiveSupport::TestCase
  test "purges expired visitor progress and its attempts, keeping users and live visitors" do
    card = flashcards(:network)
    expired = CardProgress.for_owner!("gone", card)
    expired.update_columns(expires_at: 1.minute.ago)
    ReviewAttempt.create!(visitor_id: "gone", flashcard: card, rating: "good", reviewed_at: Time.current)

    live = CardProgress.for_owner!("live", card)
    ReviewAttempt.create!(visitor_id: "live", flashcard: card, rating: "good", reviewed_at: Time.current)

    owned = CardProgress.for_owner!(users(:one), card)
    ReviewAttempt.create!(user: users(:one), flashcard: card, rating: "good", reviewed_at: Time.current)

    assert_equal({ progresses: 1, attempts: 1 }, ProgressPurge.call)

    assert_not CardProgress.exists?(expired.id)
    assert_not ReviewAttempt.exists?(visitor_id: "gone")
    assert CardProgress.exists?(live.id)
    assert ReviewAttempt.exists?(visitor_id: "live")
    assert CardProgress.exists?(owned.id)
    assert ReviewAttempt.exists?(user: users(:one))
  end
end
