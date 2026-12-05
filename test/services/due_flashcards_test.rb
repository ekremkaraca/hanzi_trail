require "test_helper"

class DueFlashcardsTest < ActiveSupport::TestCase
  setup do
    @owner = users(:one)
    Flashcard.update_all(next_review_at: 1.day.from_now)
    # These tests build their own history; start from an empty ledger and
    # give every fixture an owner-future progress row so only the cards a
    # test makes due can enter its assertions.
    ReviewAttempt.delete_all
    CardProgress.delete_all
    Flashcard.find_each do |card|
      CardProgress.for_owner!(@owner, card).update_columns(next_review_at: 1.day.from_now)
    end
  end

  test "returns due cards ordered by next review time" do
    older = flashcards(:network)
    newer = flashcards(:algorithm)

    make_due(older, at: 2.days.ago)
    make_due(newer, at: 1.hour.ago)

    assert_equal [ older, newer ], due.to_a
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

    admitted = due.to_a

    assert_equal DueFlashcards::NEW_CARDS_PER_DAY, admitted.size
    assert_equal new_cards.reverse.first(DueFlashcards::NEW_CARDS_PER_DAY), admitted
  end

  test "reviewed cards are never capped" do
    25.times do |i|
      card = Flashcard.create!(
        character: "复#{i}",
        pinyin: "fù #{i}",
        meaning: "reviewed #{i}",
        review_count: 1
      )
      make_due(card, at: 1.minute.ago)
    end

    assert_equal 25, due.count
  end

  test "new cards introduced today consume the budget" do
    introduced = Flashcard.create!(
      character: "今",
      pinyin: "jīn",
      meaning: "introduced today",
      review_count: 1
    )
    make_due(introduced, at: 1.minute.ago)
    ReviewAttempt.create!(user: @owner, flashcard: introduced, rating: "again",
                          reviewed_at: Time.current)

    20.times do |i|
      Flashcard.create!(
        character: "新#{i}",
        pinyin: "xīn #{i}",
        meaning: "new #{i}",
        next_review_at: 1.minute.ago
      )
    end

    admitted = due.to_a

    assert_includes admitted, introduced
    assert_equal 19, admitted.count { |card| card.review_count.zero? },
                 "one budget slot was spent on the card introduced today"
  end

  test "a card reviewed twice today still consumes one budget slot" do
    introduced = Flashcard.create!(
      character: "重",
      pinyin: "chóng",
      meaning: "rated again twice today",
      review_count: 2
    )
    make_due(introduced, at: 1.minute.ago)
    2.times do |i|
      ReviewAttempt.create!(user: @owner, flashcard: introduced, rating: "again",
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

    admitted = due.to_a

    assert_includes admitted, introduced
    assert_equal 19, admitted.count { |card| card.review_count.zero? },
                 "the card introduced today still holds its slot after a second Again"
  end

  test "a card carried over from yesterday does not consume today's budget" do
    carried = Flashcard.create!(
      character: "昨",
      pinyin: "zuó",
      meaning: "introduced yesterday",
      review_count: 2
    )
    make_due(carried, at: 1.minute.ago)
    2.times do |i|
      ReviewAttempt.create!(user: @owner, flashcard: carried, rating: "good",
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

    admitted = due.to_a

    assert_includes admitted, carried
    assert_equal(20, admitted.count { |card| card.review_count.zero? })
  end

  test "another owner's progress does not make a card due here" do
    card = flashcards(:network)
    CardProgress.for_owner!(users(:two), card).update_columns(next_review_at: 1.minute.ago)
    CardProgress.for_owner!(@owner, card).update_columns(next_review_at: 1.day.from_now)

    assert_not_includes due.to_a, card
  end

  test "an expired visitor row counts as no progress" do
    visitor = "visitor-abc"
    card = flashcards(:network)
    progress = CardProgress.for_owner!(visitor, card)
    progress.update_columns(next_review_at: 1.day.from_now, expires_at: 1.minute.ago)

    assert_includes DueFlashcards.call(owner: visitor).to_a, card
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

    assert_equal 25, DueFlashcards.call(owner: @owner, new_cap: nil).count
  end

  private

  def due
    DueFlashcards.call(owner: @owner)
  end

  def make_due(card, at:)
    CardProgress.for_owner!(@owner, card).update_columns(next_review_at: at)
  end
end
