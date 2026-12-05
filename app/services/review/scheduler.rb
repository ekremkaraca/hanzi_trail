module Review
  class Scheduler
    # SM-2-lite: interval = GOOD_BASE * ease^streak, adjusted per rating.
    # Ease (1.3..2.5) is two-way so a card that lapses can climb back;
    # with only decay every long-lived card would sink to the floor.
    GOOD_BASE = 3.days
    EASY_MULT = 1.3
    HARD_DIV = 2.5
    EASE_MIN = 1.3
    EASE_MAX = 2.5
    EASE_DELTA = { "again" => -0.2, "hard" => -0.1, "good" => 0.0, "easy" => +0.1 }.freeze
    # Cap so mature cards stay reachable. There is no floor: the smallest
    # interval the curve can produce is Hard at streak 0 / minimum ease
    # (3d * 1.3^0 / 2.5 = 1.2d), and Again returns 1 minute before the clamp,
    # so a minutes-level floor could never fire.
    INTERVAL_CAP = 180.days

    attr_reader :progress, :rating

    def initialize(progress:, rating:)
      @progress = progress
      @rating = rating
    end

    def call
      raise ArgumentError, "Invalid rating" unless Flashcard::REVIEW_RATINGS.include?(rating)

      progress.with_lock do
        # Not-due check inside the lock prevents double-review races. The
        # schedule belongs to the owner, not the shared card.
        raise CardProgress::CardNotDueError unless progress.next_review_at <= Time.current

        reviewed_at = Time.current
        state = next_state

        progress.update!(
          expires_at: progress.visitor_id.present? ? CardProgress::VISITOR_TTL.from_now : nil,
          difficulty: rating,
          ease: state[:ease],
          success_streak: state[:streak],
          review_count: progress.review_count + 1,
          next_review_at: state[:next_review_at],
          last_reviewed_at: reviewed_at
        )

        # Audit row in the same transaction as the state change.
        progress.flashcard.review_attempts.create!(
          progress.owner_attributes.merge(rating: rating, reviewed_at: reviewed_at)
        )
      end
    end

    private

    # All interval math keys off the PRE-update streak: incrementing
    # first would make the first-ever Good jump to 7.5d instead of 3d.
    # The streak increment only affects the *next* interval.
    def next_state
      new_ease = clamp_ease(progress.ease + EASE_DELTA.fetch(rating))
      new_streak =
        case rating
        # A lapse restarts the curve. Keeping part of the streak (the old
        # streak - 2 soft reset) let the next Good multiply a mature streak
        # straight into INTERVAL_CAP: one minute after an Again, a card with
        # streak 7/ease 2.5 jumped to 180 days. Ease still carries the memory
        # of the slip (-0.2), so recovery is slower than a fresh card's.
        when "again" then 0
        # Hard means growth *pauses* (ease penalty + division shrink
        # the interval), so pressing Hard repeatedly must shrink, not
        # compound.
        when "hard" then progress.success_streak
        else progress.success_streak + 1
        end

      { ease: new_ease, streak: new_streak, next_review_at: next_interval(new_ease).since(Time.current) }
    end

    def next_interval(new_ease)
      # Relearn is always the same minute, independent of the interval curve.
      return 1.minute if rating == "again"

      raw = GOOD_BASE * (new_ease**progress.success_streak) * RATING_FACTOR.fetch(rating)
      [ raw, INTERVAL_CAP ].min
    end

    # good divides by nothing (factor 1), hard shrinks, easy rewards.
    RATING_FACTOR = { "hard" => 1 / HARD_DIV, "good" => 1.0, "easy" => EASY_MULT }.freeze
    private_constant :RATING_FACTOR

    def clamp_ease(value)
      [ [ value, EASE_MIN ].max, EASE_MAX ].min
    end
  end
end
