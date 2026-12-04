class HskImporter
  class ImportError < StandardError; end

  SOURCE = "hsk".freeze

  # Imported cards are due immediately: the due-date pacing that the old
  # import-time stagger provided is now entirely the daily new-card cap in
  # DueFlashcards (20/day, uncapped inside an explicit hsk_level filter).
  # The stagger kept cards locked out of review for months — fatal for a
  # companion app whose whole point is drilling HSK3 words on demand —
  # while duplicating what the cap already does.

  # Entries per committed chunk. One transaction per level meant a killed
  # ssh session on Fly (scale-to-zero mid-import) rolled back everything
  # done so far; committed chunks make the import resumable - a re-run
  # skips persisted characters and continues where it stopped.
  CHUNK_SIZE = 100

  # complete-hsk-vocabulary marks proper nouns with a capitalized pinyin and
  # lists the headword sense first: 书 arrives as "Shū" / "abbr. for 书经",
  # with the common sense "shū" / "book" in a later form. Importing the
  # first form therefore taught surnames and abbreviations — 12 cards came
  # in as "surname Shui" instead of "water" — so prefer the first form
  # whose pinyin is fully lowercase and keep the headword only when it is
  # the entry's sole form. The override exists for the one entry where
  # the first common-sense form is still the wrong sense: 那's first
  # lowercase form is "nǎ" ("variant of 哪"), but the common reading is
  # "nà".
  PREFERRED_READINGS = { "那" => "nà" }.freeze

  def self.import!(path:, level: nil, hsk_level: nil)
    new(path: path, hsk_level: hsk_level || level).import!
  end

  # Validates a dataset file and returns its parsed entries. Raises ImportError
  # when the file is missing, is not valid JSON, is not an array, or contains an
  # entry the importer could not persist. The entry checks used to run only
  # during import, after HskMigrator had already deleted the old cards, so a
  # single shape-invalid entry could destroy the deck.
  def self.validate_dataset!(path)
    raise ImportError, "HSK file does not exist: #{path}" unless File.file?(path)

    data = JSON.parse(File.read(path))
    raise ImportError, "HSK data must be an array" unless data.is_a?(Array)

    validate_entries!(data, path)
    data
  rescue JSON::ParserError => e
    raise ImportError, "Invalid JSON: #{e.message}"
  end

  def self.validate_entries!(data, path)
    data.each_with_index { |entry, index| validate_entry!(entry, index: index, path: path) }
  end

  # Exercises the exact attributes import_entry persists, including the model's
  # validations. Character uniqueness is excluded: during the migration the
  # old-* cards this file replaces are still present.
  def self.validate_entry!(entry, index:, path:)
    entry_error!("expected an object", index: index, path: path) unless entry.is_a?(Hash)

    attributes = attributes_for(entry)
    card = Flashcard.new(attributes)
    card.valid?
    problems = card.errors.reject { |error| error.attribute.to_sym == :character }
    return attributes if problems.empty?

    entry_error!(
      problems.map(&:full_message).join("; "),
      index: index,
      path: path,
      character: attributes[:character]
    )
  rescue KeyError, NoMethodError, TypeError => e
    entry_error!(e.message, index: index, path: path)
  end

  def self.entry_error!(message, index:, path:, character: nil)
    subject = character ? "Invalid HSK entry #{character.inspect}" : "Invalid HSK entry"
    raise ImportError, "#{subject} at index #{index} in #{File.basename(path)}: #{message}"
  end

  # The form whose reading should be imported: an explicit preference
  # first, then the first common-sense form (a fully lowercase pinyin),
  # then the headword.
  def self.form_for(entry)
    character = entry.fetch("simplified")
    forms = entry.fetch("forms")
    raise ImportError, "Entry '#{character}' has an empty forms array" if forms.empty?

    preferred = PREFERRED_READINGS[character]
    form = preferred && forms.find { |candidate| pinyin_of(candidate) == preferred }
    form ||= forms.find { |candidate| common_sense?(candidate) }
    form || forms.first
  end

  def self.pinyin_of(form)
    form.dig("transcriptions", "pinyin").to_s
  end

  # The exact attributes import_entry persists. Shared with the preflight so an
  # entry that validates there cannot fail after the old cards are deleted.
  def self.attributes_for(entry)
    character = entry.fetch("simplified")
    form = form_for(entry)
    transcriptions = form.fetch("transcriptions")
    raise TypeError, "transcriptions must be an object" unless transcriptions.is_a?(Hash)

    {
      character: character,
      pinyin: transcriptions.fetch("pinyin"),
      meaning: form.fetch("meanings").join("; "),
      story: nil,
      story_status: "missing",
      source: SOURCE
    }
  end

  def self.common_sense?(form)
    pinyin = pinyin_of(form)
    pinyin.present? && pinyin == pinyin.downcase
  end

  def initialize(path:, hsk_level:)
    @path = path
    @hsk_level = hsk_level
  end

  def call
    import!
  end

  def import!
    data = self.class.validate_dataset!(path)

    imported = 0
    processed = 0

    data.each_slice(CHUNK_SIZE) do |slice|
      Flashcard.transaction do
        # index: dropped — the import stagger it fed was removed, and
        # import_entry only takes the entry now.
        slice.each { |entry| imported += 1 if import_entry(entry) }
      end
      processed += slice.size
      say_progress(processed, imported, data.size)
    end
  rescue KeyError => e
    raise ImportError, "Invalid HSK entry: missing #{e.key}"
  end

  private

  attr_reader :path, :hsk_level

  def import_entry(entry)
    character = entry.fetch("simplified")

    flashcard = Flashcard.find_or_initialize_by(character: character)

    return false if flashcard.persisted?

    # next_review_at is left unset: the model's create callback makes
    # imported cards due immediately; the daily cap paces arrivals.
    flashcard.assign_attributes(self.class.attributes_for(entry).merge(hsk_level: hsk_level))

    # Concurrent imports of the same character both miss the
    # find_or_initialize_by SELECT and race on INSERT. The
    # loser's unique violation must not poison the whole
    # import transaction, so save under a savepoint and
    # treat a lost race as "already imported".
    Flashcard.transaction(requires_new: true) { flashcard.save! }
    backfill_radical(entry)
    true
  rescue ActiveRecord::RecordNotUnique
    false # lost a race with a concurrent import; already counted by the winner
  end

  # The dataset's radical is the headword's Kangxi radical, so it can only
  # be attributed to a character when the entry IS that character; for
  # multi-character words it would mislabel nothing (skipped) rather than
  # guess. Runs after save so the relink callback has created the entry.
  # Curator-typed values are never overwritten.
  def backfill_radical(entry)
    character = entry.fetch("simplified")
    radical = entry["radical"]
    return unless character.length == 1 && radical.present?

    record = CharacterEntry.find_by(character: character)
    record.update!(radical: radical) if record&.radical.blank?
  end

  # Progress to stdout so a detached prod run can be polled from the log.
  def say_progress(processed, imported, total)
    Rails.logger.debug format("  %<basename>s: %<processed>d/%<total>d entries processed, %<imported>d imported",
                              basename: File.basename(path),
                              processed: processed,
                              total: total,
                              imported: imported)
  end
end
