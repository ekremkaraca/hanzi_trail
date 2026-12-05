namespace :stories do
  desc "Draft stories for storyless cards (scope: hsk3|all, default hsk3). DRY_RUN=1 prints prompts."
  task :generate, %i[scope limit] => :environment do |_t, args|
    scope = args[:scope].presence || "hsk3"
    limit = (args[:limit].presence || Stories::Generator::DEFAULT_LIMIT).to_i

    cards = case scope
            when "hsk3" then Flashcard.where(source: "hsk", hsk_level: "new-3")
            when "all" then Flashcard.all
            else abort "Unknown story scope #{scope.inspect}; use hsk3 or all."
            end

    report = Stories::Generator.call(scope: cards, limit: limit,
                                     dry_run: ENV["DRY_RUN"] == "1",
                                     output: $stdout)

    if ENV["DRY_RUN"] == "1"
      puts "Dry run: printed prompts for up to #{limit} card(s); no provider calls, no writes."
    else
      puts "Drafted #{report.drafted}, skipped #{report.skipped}, failed #{report.failed.size}."
      report.failed.each { |id, message| puts "  card #{id}: #{message}" }
      puts "Review the drafts through the Draft / Short stories filters before scaling up."
    end
  end
end
