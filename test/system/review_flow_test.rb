require "application_system_test_case"

class ReviewFlowTest < ApplicationSystemTestCase
  setup do
    # Make the queue deterministic: 网 is the only due card, 我 follows it.
    Flashcard.update_all(next_review_at: 1.day.from_now)
    flashcards(:network).update_columns(next_review_at: 1.minute.ago)
    flashcards(:hsk_one).update_columns(next_review_at: 30.seconds.ago)
  end

  test "space reveals the answer and a digit rating advances to the next card" do
    visit review_path

    assert_text "网"
    assert_no_selector "[data-review-rating]"

    find("body").send_keys(:space)

    assert_selector "[data-review-rating='3']", visible: true
    find("body").send_keys("3")

    # The Turbo stream swaps the page in place: no flash, next card visible.
    assert_selector "[data-review-target='character']", text: "我"
    assert_no_selector "[data-review-target='character']", text: "网"
    assert_current_path review_path
    progress = CardProgress.find_by!(flashcard: flashcards(:network))
    assert_equal 1, progress.review_count
    assert progress.visitor_id.present?
    assert ReviewAttempt.exists?(flashcard: flashcards(:network), rating: "good",
                                 visitor_id: progress.visitor_id)
  end
end
