class FlashcardCharacter < ApplicationRecord
  belongs_to :flashcard
  belongs_to :character_entry

  # Back the two unique indexes (flashcard_id+character_entry_id and
  # flashcard_id+position) with validations so a duplicate link surfaces as
  # a clean validation error instead of an unhandled PG RecordNotUnique.
  validates :character_entry_id, uniqueness: { scope: :flashcard_id }
  validates :position,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0
            },
            uniqueness: { scope: :flashcard_id }
end
