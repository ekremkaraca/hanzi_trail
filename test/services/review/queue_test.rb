require "test_helper"

module Review
  class QueueTest < ActiveSupport::TestCase
    setup do
      @owner = users(:one)
      Flashcard.update_all(next_review_at: 1.day.from_now)
      ReviewAttempt.delete_all
      CardProgress.delete_all
      Flashcard.find_each do |card|
        CardProgress.for_owner!(@owner, card).update_columns(next_review_at: 1.day.from_now)
      end
    end

    test "next_card returns nil when no cards are due" do
      queue = Review::Queue.new(filters: {}, owner: @owner)

      assert_nil queue.next_card
    end

    test "remaining_count returns zero when no cards are due" do
      queue = Review::Queue.new(filters: {}, owner: @owner)

      assert_equal 0, queue.remaining_count
    end

    test "next_card returns a due flashcard" do
      due_card = flashcards(:network)
      make_due(due_card, at: 1.hour.ago)

      queue = Review::Queue.new(filters: {}, owner: @owner)

      assert_equal due_card, queue.next_card
    end

    test "next_card returns earliest due flashcard first" do
      earlier_card = flashcards(:network)
      later_card = flashcards(:hsk_one)

      make_due(earlier_card, at: 2.hours.ago)
      make_due(later_card, at: 1.hour.ago)

      queue = Review::Queue.new(filters: {}, owner: @owner)

      assert_equal earlier_card, queue.next_card
    end

    test "remaining_count counts only due cards" do
      make_due(flashcards(:network), at: 2.hours.ago)
      make_due(flashcards(:hsk_one), at: 1.hour.ago)
      make_due(flashcards(:future_review), at: 1.day.from_now)

      queue = Review::Queue.new(filters: {}, owner: @owner)

      assert_equal 2, queue.remaining_count
    end

    test "next_card respects the source filter" do
      hsk_card = flashcards(:hsk_one)
      curated_card = flashcards(:network)

      hsk_card.update!(source: "hsk")
      curated_card.update!(source: "curated")
      make_due(hsk_card, at: 1.hour.ago)
      make_due(curated_card, at: 2.hours.ago)

      queue = Review::Queue.new(filters: { source: "hsk" }, owner: @owner)

      assert_equal hsk_card, queue.next_card
      assert_equal 1, queue.remaining_count
    end

    test "next_card respects the category filter" do
      technical_card = flashcards(:network)
      other_card = flashcards(:hsk_one)

      technical_card.update!(category: "technical")
      other_card.update!(category: "hsk")
      make_due(technical_card, at: 1.hour.ago)
      make_due(other_card, at: 2.hours.ago)

      queue = Review::Queue.new(filters: { category: "technical" }, owner: @owner)

      assert_equal technical_card, queue.next_card
      assert_equal 1, queue.remaining_count
    end

    test "next_card respects the story status filter" do
      missing_story_card = flashcards(:hsk_one)
      curated_story_card = flashcards(:network)

      missing_story_card.update!(story_status: "missing")
      curated_story_card.update!(story_status: "curated")
      make_due(missing_story_card, at: 2.hours.ago)
      make_due(curated_story_card, at: 1.hour.ago)

      queue = Review::Queue.new(filters: { story_status: "missing" }, owner: @owner)

      assert_equal missing_story_card, queue.next_card
      assert_equal 1, queue.remaining_count
    end

    test "next_card respects the short story pseudo filter" do
      short_story_card = flashcards(:network)
      missing_story_card = flashcards(:hsk_one)

      short_story_card.update!(story: "short", story_status: "curated")
      missing_story_card.update!(story: "", story_status: "missing")
      make_due(short_story_card, at: 1.hour.ago)
      make_due(missing_story_card, at: 2.hours.ago)

      queue = Review::Queue.new(filters: { story_status: "short" }, owner: @owner)

      assert_equal short_story_card, queue.next_card
      assert_equal 1, queue.remaining_count
    end

    test "the card and its count come from one bounded read" do
      %i[algorithm network hsk_one].each do |tag|
        make_due(flashcards(tag), at: 1.hour.ago)
      end

      queue = Review::Queue.new(filters: {}, owner: @owner)

      reads = 0
      counter = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        reads += 1 if payload[:sql].include?('FROM "flashcards"')
      end

      assert_equal 3, queue.remaining_count
      assert queue.next_card
      # next_card and remaining_count share one materialized page, so the
      # second call must not ask the database again. Two reads now: the
      # new-card budget pluck (DueFlashcards governor) + the page itself.
      assert_equal 2, reads
    ensure
      ActiveSupport::Notifications.unsubscribe(counter)
    end

    test "hsk_level filter scopes the queue to that level" do
      new3 = Flashcard.create!(character: "软3", pinyin: "ruǎn", meaning: "soft", hsk_level: "new-3", source: "hsk", next_review_at: 1.hour.ago)
      other = flashcards(:hsk_one) # old-1

      queue = Review::Queue.new(filters: { hsk_level: "new-3" }, owner: @owner)

      assert_equal new3.character, queue.next_card.character
      assert_not_includes queue.scope.to_a, other
    end

    test "an explicit hsk_level drill bypasses the daily new-card cap" do
      cards = 25.times.map do |i|
        Flashcard.create!(character: "层#{i}", pinyin: "céng", meaning: "layer",
                          source: "hsk", hsk_level: "new-3", next_review_at: 1.minute.ago)
      end

      filtered = Review::Queue.new(filters: { hsk_level: "new-3" }, owner: @owner)
      unfiltered = Review::Queue.new(filters: {}, owner: @owner)

      # Deliberate drilling wants every due word on demand...
      assert_equal cards.size, filtered.remaining_count
      # ...while unfiltered review still paces new cards at 20/day.
      assert_equal DueFlashcards::NEW_CARDS_PER_DAY, unfiltered.remaining_count
    end

    test "the due-card read is bounded by a LIMIT" do
      # The cap bounds the rows a page view can load; the LIMIT is asserted
      # in the issued SQL rather than simulated with a tiny cap, since the
      # fixtures can never reach 500 cards.
      make_due(flashcards(:algorithm), at: 1.hour.ago)
      queue = Review::Queue.new(filters: {}, owner: @owner)

      sqls = []
      counter = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        if payload[:sql].include?('FROM "flashcards"')
          sqls << [ payload[:sql], payload[:binds]&.map do |b|
            b.value
          rescue StandardError
            b
          end ]
        end
      end

      assert_equal flashcards(:algorithm), queue.next_card
    ensure
      ActiveSupport::Notifications.unsubscribe(counter)
      # Budget pluck + bounded page read (see DueFlashcards new-card governor).
      assert_equal 2, sqls.size
      # The adapter parameterizes the LIMIT (LIMIT $2), so the cap is read
      # back from the binds rather than the SQL text. The page read is the
      # one whose binds carry DUE_READ_CAP (the pluck carries the smaller
      # new-card budget).
      sql, = sqls.find { |_s, b| b&.include?(Review::Queue::DUE_READ_CAP) }
      assert sql, "no flashcards read carried LIMIT #{Review::Queue::DUE_READ_CAP}: #{sqls.inspect}"
      assert_includes sql, "LIMIT $"
      assert_not_includes sql, "COUNT(*)"
    end

    private

    def make_due(card, at:)
      CardProgress.for_owner!(@owner, card).update_columns(next_review_at: at)
    end
  end
end
