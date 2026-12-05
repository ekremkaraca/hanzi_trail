module Stories
  class Generator
    DEFAULT_LIMIT = 100
    Report = Struct.new(:drafted, :skipped, :failed, keyword_init: true)

    def self.call(scope:, limit: DEFAULT_LIMIT, dry_run: false, provider: Provider, output: nil)
      new(scope: scope, limit: limit, dry_run: dry_run, provider: provider, output: output).call
    end

    def initialize(scope:, limit: DEFAULT_LIMIT, dry_run: false, provider: Provider, output: nil)
      @scope = scope
      @limit = limit
      @dry_run = dry_run
      @provider = provider
      @output = output
      @report = Report.new(drafted: 0, skipped: 0, failed: [])
    end

    def call
      cards.each do |card|
        prompt = self.class.prompt_for(card)
        if @dry_run
          @output&.puts("--- #{card.character} (#{card.id})")
          @output&.puts(prompt)
          next
        end

        draft(card, prompt)
      end

      @report
    end

    def self.prompt_for(card)
      <<~PROMPT.squish
        Write two or three short Mandarin sentences that naturally use
        #{card.character} (#{card.pinyin}, #{card.meaning}). Use only common
        HSK 1-2 vocabulary around it. Return only the Chinese text: no pinyin,
        no translation, no quotation marks.
      PROMPT
    end

    private

    def cards
      @scope.where(story: [ nil, "" ]).where(story_status: "missing").limit(@limit)
    end

    def draft(card, prompt)
      story = @provider.call(prompt)
      # A curator may have filled the card while the provider was thinking;
      # the guarded update turns that into a skip instead of overwriting them.
      updated = Flashcard.where(id: card.id, story: [ nil, "" ])
                         .update_all(story: story, story_status: "draft", updated_at: Time.current)

      if updated.zero?
        @report.skipped += 1
      else
        @report.drafted += 1
      end
    rescue StandardError => e
      @report.failed << [ card.id, "#{e.class}: #{e.message}" ]
    end
  end
end
