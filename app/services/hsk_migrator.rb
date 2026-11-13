# Replaces the HSK 2.0 (old-*) flashcards with the HSK 3.0 (new-1..new-5)
# dataset. Extracted from the hsk:migrate_to_v3 rake task so the
# preflight-before-delete ordering is testable against real dataset files.
class HskMigrator
  LEVELS = (1..5)

  def self.call(dir: Rails.root.join("vendor/datasets/hsk/new"))
    new(dir: dir).call
  end

  def initialize(dir:)
    @dir = Pathname.new(dir)
  end

  def call
    paths = LEVELS.map { |level| dir.join("#{level}.json") }

    # Preflight every replacement file BEFORE deleting anything. The import
    # below commits in chunks (resumable by design - see HskImporter), so a
    # missing or malformed file discovered mid-import would already have
    # destroyed the old cards and their review history with no way back.
    paths.each { |path| HskImporter.validate_dataset!(path) }

    # Deletion must precede import: HskImporter skips persisted characters,
    # so any old card left behind (e.g. 爱) would block its new-N replacement
    # and keep the stale old-1 tag.
    old = Flashcard.where(source: "hsk").where("hsk_level LIKE ?", "old-%")
    Rails.logger.info "Deleting #{old.count} HSK 2.0 cards (their review attempts go with them)"
    old.destroy_all

    LEVELS.zip(paths).each do |level, path|
      Rails.logger.info "Importing new-#{level}"
      HskImporter.import!(path: path, hsk_level: "new-#{level}")
    end

    Rails.logger.info format("HSK 3.0 migration complete: %<card_count>d hsk cards, %<entry_count>d characters linked.",
                             card_count: Flashcard.where(source: "hsk").count,
                             entry_count: CharacterEntry.count)
  end

  private

  attr_reader :dir
end
