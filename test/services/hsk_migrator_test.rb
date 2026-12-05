require "test_helper"
require "tmpdir"
require "fileutils"

# Regression tests: the migration used to destroy the old HSK
# cards (and their review history) before checking that the replacement
# dataset files were present and usable. A missing or malformed file then
# left the deck half-migrated with no way back. The preflight must run first.
class HskMigratorTest < ActiveSupport::TestCase
  SAMPLE = Rails.root.join("test/fixtures/files/hsk_v3_sample.json")
  MALFORMED = Rails.root.join("test/fixtures/files/hsk_malformed.json")

  test "a missing replacement file aborts before deleting old cards" do
    card = flashcards(:hsk_one) # an old-1 HSK card
    attempt = card.review_attempts.create!(rating: "good", user: users(:one))

    Dir.mktmpdir do |dir|
      # Only four of the five required files are present.
      (1..4).each { |level| FileUtils.cp(SAMPLE, File.join(dir, "#{level}.json")) }

      assert_raises(HskImporter::ImportError) { HskMigrator.call(dir: dir) }
    end

    assert Flashcard.exists?(card.id), "the old card must survive a failed preflight"
    assert ReviewAttempt.exists?(attempt.id), "its review history must survive a failed preflight"
  end

  test "a malformed replacement file aborts before deleting old cards" do
    card = flashcards(:hsk_one)
    attempt = card.review_attempts.create!(rating: "good", user: users(:one))

    Dir.mktmpdir do |dir|
      FileUtils.cp(MALFORMED, File.join(dir, "1.json"))
      (2..5).each { |level| FileUtils.cp(SAMPLE, File.join(dir, "#{level}.json")) }

      assert_raises(HskImporter::ImportError) { HskMigrator.call(dir: dir) }
    end

    assert Flashcard.exists?(card.id), "the old card must survive a failed preflight"
    assert ReviewAttempt.exists?(attempt.id), "its review history must survive a failed preflight"
  end

  # Regression: the preflight only checked that the file parsed as an array,
  # while the per-entry shape checks ran during import - after the old cards
  # had been destroyed. One entry missing "meanings" was enough to lose the
  # deck.
  test "a shape-invalid entry aborts before deleting old cards" do
    card = flashcards(:hsk_one)
    attempt = card.review_attempts.create!(rating: "good", user: users(:one))

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "1.json"), [
        { "simplified" => "爱", "forms" => [ { "transcriptions" => { "pinyin" => "ài" } } ] }
      ].to_json)
      (2..5).each { |level| FileUtils.cp(SAMPLE, File.join(dir, "#{level}.json")) }

      assert_raises(HskImporter::ImportError) { HskMigrator.call(dir: dir) }
    end

    assert Flashcard.exists?(card.id), "the old card must survive a failed preflight"
    assert ReviewAttempt.exists?(attempt.id), "its review history must survive a failed preflight"
  end

  test "a complete, valid dataset migrates: old cards removed, new cards imported" do
    old_card = flashcards(:hsk_one)

    Dir.mktmpdir do |dir|
      (1..5).each { |level| FileUtils.cp(SAMPLE, File.join(dir, "#{level}.json")) }

      HskMigrator.call(dir: dir)
    end

    assert_not Flashcard.exists?(old_card.id), "old-1 cards are replaced"
    assert Flashcard.exists?(character: "八"), "new-1 cards are imported"
  end
end
