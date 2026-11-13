module Flashcards
  class RowComponent < ViewComponent::Base
    def initialize(flashcard:)
      @flashcard = flashcard
    end

    private

    attr_reader :flashcard

    def source_label
      flashcard.source.presence || "curated"
    end

    # A "curated" source badge next to the "Curated Story" status badge
    # says the same thing twice; keep only the status one.
    def show_source_badge?
      !(source_label == "curated" && flashcard.story_curated?)
    end

    def hsk_level_label
      Flashcard.hsk_level_label(flashcard.hsk_level) if flashcard.hsk_level.present?
    end
  end
end
