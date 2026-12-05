class CharacterLinker
  def self.call(flashcard)
    new(flashcard).call
  end

  def initialize(flashcard)
    @flashcard = flashcard
  end

  def call
    FlashcardCharacter.transaction do
      # Capture the entries this card used before wiping its links, so any
      # entry that ends up with no remaining links can be pruned (entries are
      # derived data, not curator-owned records). Mirrors Flashcard's destroy
      # pruning so editing a card's character no longer orphans stale rows.
      previous_links = flashcard.flashcard_characters.includes(:character_entry).to_a

      # A just-created card (or a first-ever link) has nothing to wipe; the
      # emptiness check also keeps a repeated call after create! correct,
      # which a previous_changes heuristic would not.
      flashcard.flashcard_characters.destroy_all if previous_links.any?
      previously_linked = previous_links.map(&:character_entry)
      linked_characters = {}

      flashcard.character.each_char.with_index do |char, index|
        next if linked_characters.key?(char)

        entry = find_or_create_character_entry(char)

        flashcard.flashcard_characters.create!(
          character_entry: entry,
          position: index
        )

        linked_characters[char] = true
      end

      # Prune entries that lost all links during this relink. "No remaining
      # links" is checked and deleted in ONE statement (NOT IN subquery +
      # delete_all), so a concurrent relink cannot slip a new link between a
      # check and a cascading destroy — the old `entry.destroy if
      # entry.deletable?` could cascade-delete another card's fresh link.
      # Avoids where.missing because its LEFT JOIN subquery is rejected by
      # pgrust ("write target without a single producer chain"), and NOT IN
      # is portable across engines. Mirrors
      # Flashcard#prune_orphaned_character_entries.
      next if previously_linked.empty?

      CharacterEntry
        .where(id: previously_linked.map(&:id))
        .where.not(id: FlashcardCharacter.select(:character_entry_id))
        .delete_all
    end
  end

  private

  attr_reader :flashcard

  # Concurrent relinks of the same new hanzi both miss the
  # find_or_create_by SELECT and race on the INSERT. The
  # loser's unique violation would poison the surrounding
  # transaction, so the check-then-insert runs under a
  # savepoint: the failed INSERT rolls back to it and the
  # row the winner created is reused.
  def find_or_create_character_entry(char)
    CharacterEntry.transaction(requires_new: true) do
      CharacterEntry.find_or_create_by!(character: char)
    end
  rescue ActiveRecord::RecordNotUnique
    CharacterEntry.find_by!(character: char)
  end
end
