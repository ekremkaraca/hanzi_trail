require "test_helper"

class AccountsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one)
    @card = flashcards(:network)
    ReviewAttempt.create!(user: users(:one), flashcard: @card, rating: "good", reviewed_at: Time.current)
    CardProgress.for_owner!(users(:one), @card)
  end

  test "deleting the account removes its data and signs out" do
    user = users(:one)

    assert_difference -> { User.count }, -1 do
      delete account_path
    end

    assert_redirected_to root_path
    assert_equal "Your account and progress were deleted.", flash[:notice]
    assert_not ReviewAttempt.exists?(user_id: user.id)
    assert_not CardProgress.exists?(user_id: user.id)
    assert_not Session.exists?(user_id: user.id)
    assert_empty cookies[:session_id]
  end

  test "guests cannot delete an account" do
    sign_out

    assert_no_difference -> { User.count } do
      delete account_path
    end

    assert_redirected_to new_session_path
  end
end
