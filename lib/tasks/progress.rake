namespace :progress do
  desc "Move legacy deck-wide SRS and ownerless attempts onto the oldest account"
  task adopt_legacy: :environment do
    result = ProgressAdoption.call
    puts "Adopted #{result[:attempts]} attempt(s), seeded #{result[:seeded]} progress row(s), reset #{result[:reset]} card(s)."
  end

  desc "Delete anonymous progress and attempts whose one-hour window has closed"
  task purge: :environment do
    result = ProgressPurge.call
    puts "Purged #{result[:progresses]} expired progress row(s) and #{result[:attempts]} attempt(s)."
  end
end
