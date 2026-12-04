require "test_helper"

class DueFlashcardsTest < ActiveSupport::TestCase
  setup do
    Flashcard.update_all(next_review_at: 1.day.from_now)
    # The daily budget is global, so the fixture's recent attempt on an
    # otherwise-unreviewed card would consume a slot in every test here.
    # These tests build their own history; start from an empty ledger.
    ReviewAttempt.delete_all
  end

  test "returns due cards ordered by next review time" do
    older = flashcards(:network)
    newer = flashcards(:algorithm)

    older.update!(next_review_at: 2.days.ago)
    newer.update!(next_review_at: 1.hour.ago)

    assert_equal [ older, newer ], DueFlashcards.call.to_a
  end

  test "caps never-reviewed cards at the daily budget, oldest-due first" do
    new_cards = Array.new(25) do |i|
      Flashcard.create!(
        character: "字#{i}",
        pinyin: "zì #{i}",
        meaning: "counter #{i}",
        next_review_at: i.minutes.ago
      )
    end

    admitted = DueFlashcards.call.to_a

    assert_equal DueFlashcards::NEW_CARDS_PER_DAY, admitted.size
    # due_for_review sorts oldest-first: the budget goes to the 20 cards
    # that have waited longest (created newest -> oldest, so take the tail).
    assert_equal new_cards.reverse.first(DueFlashcards::NEW_CARDS_PER_DAY), admitted
  end

  test "reviewed cards are never capped" do
    25.times do |i|
      Flashcard.create!(
        character: "复#{i}",
        pinyin: "fù #{i}",
        meaning: "reviewed #{i}",
        review_count: 1,
        next_review_at: 1.minute.ago
      )
    end

    assert_equal 25, DueFlashcards.call.count
  end

  test "new cards introduced today consume the budget" do
    introduced = Flashcard.create!(
      character: "今",
      pinyin: "jīn",
      meaning: "introduced today",
      review_count: 1,
      next_review_at: 1.minute.ago
    )
    ReviewAttempt.create!(flashcard: introduced, rating: "again",
                          reviewed_at: Time.current)

    20.times do |i|
      Flashcard.create!(
        character: "新#{i}",
        pinyin: "xīn #{i}",
        meaning: "new #{i}",
        next_review_at: 1.minute.ago
      )
    end

    admitted = DueFlashcards.call.to_a

    assert_includes admitted, introduced
    assert_equal 19, admitted.count { |card| card.review_count.zero? },
                 "one budget slot was spent on the card introduced today"
  end

  test "a card reviewed twice today still consumes one budget slot" do
    # The old counter keyed on review_count == 1, so a second "again"
    # today pushed the card to 2 and freed its slot - the cap leaked
    # toward more new cards on exactly the days a learner struggled.
    introduced = Flashcard.create!(
      character: "重",
      pinyin: "chóng",
      meaning: "rated again twice today",
      review_count: 2,
      next_review_at: 1.minute.ago
    )
    2.times do |i|
      ReviewAttempt.create!(flashcard: introduced, rating: "again",
                            reviewed_at: i.minutes.ago)
    end

    20.times do |i|
      Flashcard.create!(
        character: "又#{i}",
        pinyin: "yòu #{i}",
        meaning: "new #{i}",
        next_review_at: 1.minute.ago
      )
    end

    admitted = DueFlashcards.call.to_a

    assert_includes admitted, introduced
    assert_equal 19, admitted.count { |card| card.review_count.zero? },
                 "the card introduced today still holds its slot after a second Again"
  end

  test "a card carried over from yesterday does not consume today's budget" do
    carried = Flashcard.create!(
      character: "昨",
      pinyin: "zuó",
      meaning: "introduced yesterday",
      review_count: 2,
      next_review_at: 1.minute.ago
    )
    2.times do |i|
      ReviewAttempt.create!(flashcard: carried, rating: "good",
                            reviewed_at: 1.day.ago - i.minutes)
    end

    20.times do |i|
      Flashcard.create!(
        character: "续#{i}",
        pinyin: "xù #{i}",
        meaning: "new #{i}",
        next_review_at: 1.minute.ago
      )
    end

    admitted = DueFlashcards.call.to_a

    assert_includes admitted, carried
    assert_equal(20, admitted.count { |card| card.review_count.zero? })
  end

  test "nil cap disables the governor" do
    25.times do |i|
      Flashcard.create!(
        character: "免#{i}",
        pinyin: "miǎn #{i}",
        meaning: "uncapped #{i}",
        next_review_at: 1.minute.ago
      )
    end

    assert_equal 25, DueFlashcards.call(new_cap: nil).count
  end
end
