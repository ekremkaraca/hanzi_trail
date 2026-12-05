require "test_helper"

class ProgressClaimFlowTest < ActionDispatch::IntegrationTest
  setup do
    @card = flashcards(:network)
    CardProgress.delete_all
    ReviewAttempt.delete_all
    @card.update_columns(next_review_at: 1.minute.ago)
  end

  test "signing in keeps the anonymous hour" do
    patch review_flashcard_path(@card), params: { review: { rating: "good" } }
    visitor_id = CardProgress.last.visitor_id
    assert visitor_id.present?

    post session_path, params: { email_address: users(:two).email_address, password: "password" }

    assert_redirected_to root_path
    assert_not CardProgress.exists?(visitor_id: visitor_id)
    assert CardProgress.exists?(user: users(:two), flashcard: @card)
    assert ReviewAttempt.exists?(user: users(:two), flashcard: @card)
  end

  test "signing up keeps the anonymous hour" do
    patch review_flashcard_path(@card), params: { review: { rating: "good" } }
    visitor_id = CardProgress.last.visitor_id

    post registration_path, params: { email_address: "claim@example.com", password: "correct horse battery" }

    user = User.find_by!(email_address: "claim@example.com")
    assert_redirected_to review_path
    assert_not CardProgress.exists?(visitor_id: visitor_id)
    assert CardProgress.exists?(user: user, flashcard: @card)
  end
end
