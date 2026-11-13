namespace :hsk do
  desc "Replace HSK 2.0 (old-*) flashcards with HSK 3.0 (new-1..new-5). " \
       "Validates every replacement file before deleting anything. " \
       "Review attempts attached to deleted cards are cascade-removed. " \
       "Idempotent: safe to re-run."
  task migrate_to_v3: :environment do
    HskMigrator.call
  end
end
