require "test_helper"

class FlashcardCharacterTest < ActiveSupport::TestCase
  test "requires non-negative position" do
    link = FlashcardCharacter.new(
      flashcard: flashcards(:network),
      character_entry: character_entries(:one),
      position: -1
    )

    assert_not link.valid?
  end

  test "rejects a duplicate entry link on the same card" do
    card = flashcards(:network)
    entry = character_entries(:one)
    FlashcardCharacter.create!(flashcard: card, character_entry: entry, position: 0)

    dup = FlashcardCharacter.new(flashcard: card, character_entry: entry, position: 1)

    assert_not dup.valid?
    assert dup.errors.of_kind?(:character_entry_id, :taken)
  end

  test "rejects a duplicate position on the same card" do
    card = flashcards(:network)
    other_entry = CharacterEntry.create!(character: "试")
    FlashcardCharacter.create!(flashcard: card, character_entry: character_entries(:one), position: 0)

    dup = FlashcardCharacter.new(flashcard: card, character_entry: other_entry, position: 0)

    assert_not dup.valid?
    assert dup.errors.of_kind?(:position, :taken)
  end
end
