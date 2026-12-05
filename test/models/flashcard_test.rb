require "test_helper"

class FlashcardTest < ActiveSupport::TestCase
  setup do
    @default_card = flashcards(:network)
    @future_review = flashcards(:future_review)
    @overdue_review = flashcards(:overdue_review)
  end
  test "valid with required fields" do
    card = Flashcard.new(
      character: "新",
      pinyin: "xīn",
      meaning: "new"
    )

    assert card.valid?, card.errors.full_messages.to_sentence
    assert_equal "new", card.difficulty
    assert_equal 0, card.review_count
    assert card.next_review_at.present?
  end

  test "character must be unique" do
    duplicate = Flashcard.new(
      character: @default_card.character,
      pinyin: "wǎng",
      meaning: "network"
    )

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:character], "has already been taken"
  end

  test "due_for_review returns cards whose next_review_at is in the past" do
    overdue_review = flashcards(:overdue_review)
    future_review = flashcards(:future_review)

    assert_includes Flashcard.due_for_review, overdue_review
    assert_not_includes Flashcard.due_for_review, future_review
  end

  test "defaults story status to missing when story is blank" do
    flashcard = Flashcard.new(
      character: "新",
      pinyin: "xīn",
      meaning: "new",
      category: "general",
      difficulty: "new",
      review_count: 0,
      next_review_at: Time.current
    )

    assert flashcard.valid?
    assert_equal "missing", flashcard.story_status
  end

  test "defaults story status to curated when story is present" do
    flashcard = Flashcard.new(
      character: "文",
      pinyin: "wén",
      meaning: "text; writing",
      story: "A written mark becomes meaning.",
      category: "general",
      difficulty: "new",
      review_count: 0,
      next_review_at: Time.current
    )

    assert flashcard.valid?
    assert_equal "curated", flashcard.story_status
  end

  test "allows draft story status" do
    flashcard = flashcards(:network)

    flashcard.story_status = "draft"

    assert flashcard.valid?
  end

  test "editing a draft card's story keeps it a draft" do
    flashcard = flashcards(:network)
    flashcard.update!(story_status: "draft", story: "A first draft.")

    flashcard.update!(story: "A revised draft.")

    assert_equal "draft", flashcard.story_status
  end

  test "clearing a draft card's story marks it missing" do
    flashcard = flashcards(:network)
    flashcard.update!(story_status: "draft", story: "A first draft.")

    flashcard.update!(story: "")

    assert_equal "missing", flashcard.story_status
  end

  test "rejects invalid story status" do
    flashcard = flashcards(:network)

    flashcard.story_status = "published"

    assert_not flashcard.valid?
    assert_includes flashcard.errors[:story_status], "is not included in the list"
  end

  test "search returns all flashcards when query is blank" do
    assert_equal Flashcard.count, Flashcard.search("").count
  end

  test "search finds flashcard by character" do
    results = Flashcard.search("网")

    assert_includes results, @default_card
  end

  test "search finds flashcard by pinyin" do
    results = Flashcard.search("wǎng")

    assert_includes results, @default_card
  end

  test "search finds flashcard by meaning" do
    results = Flashcard.search("network")

    assert_includes results, @default_card
  end

  test "search finds flashcard by category" do
    results = Flashcard.search("technical")

    assert_includes results, @default_card
  end

  test "search safely handles wildcard characters" do
    result = Flashcard.search("%")

    assert_empty result
  end

  test "story_missing? returns true for missing story status" do
    flashcard = flashcards(:hsk_one)
    flashcard.story_status = "missing"

    assert flashcard.story_missing?
    assert_not flashcard.story_curated?
    assert_not flashcard.story_draft?
  end

  test "story_draft? returns true for draft story status" do
    flashcard = flashcards(:network)
    flashcard.story_status = "draft"

    assert flashcard.story_draft?
    assert_not flashcard.story_curated?
    assert_not flashcard.story_missing?
  end

  test "story_curated? returns true for curated story status" do
    flashcard = flashcards(:network)
    flashcard.story_status = "curated"

    assert flashcard.story_curated?
    assert_not flashcard.story_draft?
    assert_not flashcard.story_missing?
  end

  test "short_story returns true for short non-blank story" do
    flashcard = flashcards(:network)
    flashcard.story = "A network of connections."

    assert flashcard.short_story?
  end

  test "short_story returns false for blank story" do
    flashcard = flashcards(:hsk_one)
    flashcard.story = nil

    assert_not flashcard.short_story?
  end

  test "rejects overly long story" do
    card = flashcards(:network)
    card.story = "x" * 2_001

    assert_not card.valid?
    assert_includes card.errors[:story], "is too long (maximum is 2000 characters)"
  end

  test "by_source scope filters by source" do
    curated = flashcards(:network)
    hsk = flashcards(:hsk_one)

    assert_includes Flashcard.by_source("curated"), curated
    assert_not_includes Flashcard.by_source("curated"), hsk
  end

  test "by_source scope returns all when blank" do
    assert_equal Flashcard.count, Flashcard.by_source("").count
  end

  # Regression: an unknown source filtered to an impossible row set (0 cards)
  # while an unknown story_status was silently ignored (all cards) — two
  # different behaviours for the same class of junk input. Enum-backed filters
  # now agree: an unknown value behaves like no filter.
  test "by_source scope ignores an unknown source instead of matching nothing" do
    assert_equal Flashcard.count, Flashcard.by_source("BOGUS").count
  end

  test "by_hsk_level scope filters by hsk level" do
    hsk_one = flashcards(:hsk_one)
    curated = flashcards(:network)

    assert_includes Flashcard.by_hsk_level("old-1"), hsk_one
    assert_not_includes Flashcard.by_hsk_level("old-1"), curated
  end

  test "by_hsk_level scope returns all when blank" do
    assert_equal Flashcard.count, Flashcard.by_hsk_level("").count
  end

  test "by_category scope filters by category" do
    technical = flashcards(:network)
    education = flashcards(:overdue_review)

    assert_includes Flashcard.by_category("technical"), technical
    assert_not_includes Flashcard.by_category("technical"), education
  end

  test "by_category scope returns all when blank" do
    assert_equal Flashcard.count, Flashcard.by_category("").count
  end

  test "by_story_status scope filters by story status" do
    @default_card.update!(story_status: "curated")
    hsk = flashcards(:hsk_one)
    hsk.update!(story_status: "missing")

    assert_includes Flashcard.by_story_status("curated"), @default_card
    assert_not_includes Flashcard.by_story_status("curated"), hsk
  end

  test "by_story_status scope returns all when blank" do
    assert_equal Flashcard.count, Flashcard.by_story_status("").count
  end

  test "by_story_status scope ignores an unknown value instead of blanking the index" do
    assert_equal Flashcard.count, Flashcard.by_story_status("bogus").count
  end

  test "missing_story scope returns cards with missing story" do
    @default_card.update!(story_status: "curated")
    hsk = flashcards(:hsk_one)
    hsk.update!(story_status: "missing")

    assert_includes Flashcard.missing_story, hsk
    assert_not_includes Flashcard.missing_story, @default_card
  end

  test "draft_story scope returns cards with draft story" do
    @default_card.update!(story_status: "draft")
    hsk = flashcards(:hsk_one)
    hsk.update!(story_status: "missing")

    assert_includes Flashcard.draft_story, @default_card
    assert_not_includes Flashcard.draft_story, hsk
  end

  test "curated_story scope returns cards with curated story" do
    @default_card.update!(story_status: "curated")
    hsk = flashcards(:hsk_one)
    hsk.update!(story_status: "missing")

    assert_includes Flashcard.curated_story, @default_card
    assert_not_includes Flashcard.curated_story, hsk
  end

  test "short_story scope returns cards with short non-blank stories" do
    @default_card.update!(story: "Short story.")
    long = flashcards(:algorithm)
    long.update!(story: "x" * Flashcard::SHORT_STORY_LENGTH)

    assert_includes Flashcard.short_story, @default_card
    assert_not_includes Flashcard.short_story, long
  end

  test "short_story scope excludes blank and nil stories" do
    flashcards(:hsk_one).update!(story: "")
    flashcards(:hsk_two).update!(story: nil)
    flashcards(:network).update!(story: "x" * Flashcard::SHORT_STORY_LENGTH)
    flashcards(:algorithm).update!(story: "x" * Flashcard::SHORT_STORY_LENGTH)
    flashcards(:future_review).update!(story: "x" * Flashcard::SHORT_STORY_LENGTH)
    flashcards(:overdue_review).update!(story: "x" * Flashcard::SHORT_STORY_LENGTH)

    assert_empty Flashcard.short_story
  end

  test "rejects invalid source" do
    card = flashcards(:network)
    card.source = "invalid"

    assert_not card.valid?
    assert_includes card.errors[:source], "is not included in the list"
  end

  test "rejects invalid difficulty" do
    card = flashcards(:network)
    card.difficulty = "impossible"

    assert_not card.valid?
    assert_includes card.errors[:difficulty], "is not included in the list"
  end

  test "rejects negative review count" do
    card = flashcards(:network)
    card.review_count = -1

    assert_not card.valid?
    assert_includes card.errors[:review_count], "must be greater than or equal to 0"
  end

  test "sync_story_status does not override existing status when story unchanged" do
    card = flashcards(:network)
    existing_story = card.story
    card.assign_attributes(story: existing_story, story_status: "draft")

    card.send(:sync_story_status)

    assert_equal "draft", card.story_status
  end

  test "rejects overly long components" do
    card = flashcards(:network)
    card.components = "x" * 1_001

    assert_not card.valid?
    assert_includes card.errors[:components], "is too long (maximum is 1000 characters)"
  end

  test "rejects overly long literal meaning" do
    card = flashcards(:network)
    card.literal_meaning = "x" * 501

    assert_not card.valid?
    assert_includes card.errors[:literal_meaning], "is too long (maximum is 500 characters)"
  end

  test "rejects overly long mnemonic" do
    card = flashcards(:network)
    card.mnemonic = "x" * 1_001

    assert_not card.valid?
    assert_includes card.errors[:mnemonic], "is too long (maximum is 1000 characters)"
  end

  test "rejects overly long usage note" do
    card = flashcards(:network)
    card.usage_note = "x" * 1_001

    assert_not card.valid?
    assert_includes card.errors[:usage_note], "is too long (maximum is 1000 characters)"
  end

  test "rejects overly long meaning" do
    card = flashcards(:network)
    card.meaning = "x" * 501

    assert_not card.valid?
    assert_includes card.errors[:meaning], "is too long (maximum is 500 characters)"
  end

  test "sets story status to missing when story is blank on create" do
    card = Flashcard.create!(
      character: "明",
      pinyin: "míng",
      meaning: "bright",
      story: ""
    )

    assert_equal "missing", card.reload.story_status
  end

  test "sets story status to curated when story is present on create" do
    card = Flashcard.create!(
      character: "術",
      pinyin: "xué",
      meaning: "study",
      story: "A learning-related character."
    )

    assert_equal "curated", card.reload.story_status
  end

  test "preserves explicit draft story status" do
    card = flashcards(:network)

    card.update!(
      story: "Needs editorial review.",
      story_status: "draft"
    )

    assert_equal "draft", card.reload.story_status
  end

  test "updates missing story status when story is added" do
    card = flashcards(:hsk_one)
    card.update!(story: "")

    assert_equal "missing", card.reload.story_status

    card.update!(story: "Now this card has a story.")

    assert_equal "curated", card.reload.story_status
  end

  test "character linker creates entries for multi character word" do
    card = Flashcard.create!(
      character: "网络",
      pinyin: "wǎngluò",
      meaning: "network"
    )

    CharacterLinker.call(card)

    assert_equal 2, card.flashcard_characters.count
  end

  test "with_story_filter short returns short stories" do
    results = Flashcard.with_story_filter("short")

    assert results.all?(&:short_story?)
  end

  test "with_story_filter curated returns curated cards" do
    results = Flashcard.with_story_filter("curated")

    assert(results.all? { |card| card.story_status == "curated" })
  end

  test "create links each character to an entry automatically" do
    card = Flashcard.create!(character: "电话", pinyin: "diànhuà", meaning: "telephone")

    assert_equal %w[电 话], card.reload.character_entries.map(&:character)
  end

  test "changing character relinks entries" do
    card = Flashcard.create!(character: "电", pinyin: "diàn", meaning: "electric")
    assert_equal [ "电" ], card.character_entries.map(&:character)

    card.update!(character: "电话")

    assert_equal %w[电 话], card.reload.character_entries.map(&:character)
  end

  test "unrelated update does not rebuild links" do
    card = Flashcard.create!(character: "电", pinyin: "diàn", meaning: "electric")
    link = card.flashcard_characters.first

    card.update!(meaning: "electricity")

    assert_equal link.id, card.reload.flashcard_characters.first.id
  end

  # Regression: destroying a card left its CharacterEntry rows behind when no
  # other card used them, accumulating orphans on every delete.
  test "destroying a card prunes entries only it used" do
    card = Flashcard.create!(character: "鑫淼", pinyin: "xīnmiǎo", meaning: "prosperous")

    assert_difference("CharacterEntry.count", -2) do
      card.destroy
    end

    assert_not CharacterEntry.exists?(character: "鑫")
    assert_not CharacterEntry.exists?(character: "淼")
  end

  test "destroying a card keeps entries another card still uses" do
    shared = Flashcard.create!(character: "中国", pinyin: "zhōngguó", meaning: "China")
    other = Flashcard.create!(character: "美国", pinyin: "měiguó", meaning: "USA")
    entry = CharacterEntry.find_by!(character: "国")

    # Only 国 is shared; 中 and 美 are unique to their cards.
    assert_difference("CharacterEntry.count", -1) do
      shared.destroy
    end

    assert CharacterEntry.exists?(entry.id)
    assert_includes other.reload.character_entries, entry
  end

  # pgrust rejects DELETE ... WHERE id IN (SELECT ... LEFT JOIN ...), so the
  # prune must stay a portable NOT IN subquery rather than where.missing.
  test "orphan prune uses a portable NOT IN delete" do
    card = Flashcard.create!(character: "鑫淼", pinyin: "xīnmiǎo", meaning: "prosperous")

    deletes = capture_sql { card.destroy }.select do |sql|
      sql.include?("DELETE FROM \"character_entries\"")
    end
    prune = deletes.find { |sql| sql.include?("flashcard_characters") }

    assert prune, "expected a pruning DELETE, got:\n#{deletes.join("\n")}"
    assert_match(/NOT IN/i, prune)
    assert_no_match(/LEFT OUTER JOIN/i, prune)
  end

  test "preload_character_links! hydrates once and serves checks in memory" do
    card = Flashcard.create!(character: "网络", pinyin: "wǎngluò", meaning: "network").reload

    card.preload_character_links!
    assert card.association(:flashcard_characters).loaded?

    # Guard + ordered list must not hit the database after hydration.
    assert_no_sql do
      assert card.character_links?
      assert card.character_links?
      assert_equal(%w[网 络], card.ordered_characters.map { |l| l.character_entry.character })
    end

    # Idempotent: a second call neither reloads nor re-queries.
    assert_no_sql { card.preload_character_links! }
  end

  test "character_links? is false for an unlinked card" do
    card = flashcards(:network)
    card.flashcard_characters.delete_all

    assert_not card.reload.character_links?
  end

  test "normalize_pinyin strips tones and case" do
    assert_equal "wangluo", Flashcard.normalize_pinyin("Wǎngluò")
    assert_equal "shuju", Flashcard.normalize_pinyin("shǔjù")
    assert_equal "", Flashcard.normalize_pinyin(nil)
  end

  test "pinyin_sort_key is maintained on create and update" do
    card = Flashcard.create!(character: "数据", pinyin: "shùjù", meaning: "data")
    assert_equal "shuju", card.pinyin_sort_key

    card.update!(pinyin: "cèshì")
    assert_equal "ceshi", card.reload.pinyin_sort_key
  end

  test "ease and success_streak mirror their check constraints" do
    card = Flashcard.new(character: "测", pinyin: "cè", meaning: "test")

    card.ease = 1.2
    assert_not card.valid?
    card.ease = 2.6
    assert_not card.valid?
    card.ease = 2.0
    assert card.valid?

    card.success_streak = -1
    assert_not card.valid?
    card.success_streak = 3
    assert card.valid?
  end

  private

  # Fails when the block issues any non-cached SQL.
  def assert_no_sql(&)
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries << payload[:sql] unless payload[:cached] || payload[:name] == "SCHEMA"
    end

    yield

    assert_empty queries, "expected no database queries, got:\n#{queries.join("\n")}"
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end
