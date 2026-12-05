class DueFlashcards
  # Daily ceiling on never-reviewed cards entering the queue. The importer's
  # date stagger spreads arrivals across months; this is the runtime governor
  # that keeps "today" a fixed-size choice no matter how much has accumulated
  # (bulk import, long break, many filters). Cards already in the SRS cycle
  # are never capped - repetitions must not be starved.
  NEW_CARDS_PER_DAY = 20

  def self.call(owner:, scope: Flashcard.all, new_cap: NEW_CARDS_PER_DAY)
    new(scope, owner, new_cap).call
  end

  def initialize(scope, owner, new_cap)
    @scope = scope
    @owner = owner
    @new_cap = new_cap
  end

  def call
    due = due_scope
    return due if new_cap.nil?

    remaining = [ new_cap - introduced_today, 0 ].max
    new_due = due.where(card_progresses: { id: nil })
    admitted_ids = remaining.zero? ? [] : new_due.limit(remaining).pluck(:id)

    # Cards with an active progress row are reviews, not introductions; only
    # missing-progress rows compete for today's new-card budget.
    due.where("card_progresses.id IS NOT NULL OR flashcards.id IN (?)", admitted_ids)
  end

  private

  attr_reader :scope, :owner, :new_cap

  # Due for THIS owner: no progress row (new card, subject to the cap) or an
  # active row whose next_review_at has passed. Expired visitor rows are
  # excluded from the join, so they read as missing and the card is new again.
  def due_scope
    scope
      .joins(owner_join)
      .where(<<~SQL.squish, now: Time.current)
        card_progresses.id IS NULL
        OR (
          (card_progresses.expires_at IS NULL OR card_progresses.expires_at > :now)
          AND card_progresses.next_review_at <= :now
        )
      SQL
      .order(Arel.sql("COALESCE(card_progresses.next_review_at, flashcards.next_review_at)"), :id)
  end

  def owner_join
    ActiveRecord::Base.sanitize_sql_array([
                                            "LEFT JOIN card_progresses ON card_progresses.flashcard_id = flashcards.id " \
                                            "AND card_progresses.#{owner_column} = ? " \
                                            "AND (card_progresses.expires_at IS NULL OR card_progresses.expires_at > ?)",
                                            owner_id,
                                            Time.current
                                          ])
  end

  def owner_column
    owner.is_a?(User) ? "user_id" : "visitor_id"
  end

  def owner_id
    owner.is_a?(User) ? owner.id : owner.to_s
  end

  # New cards introduced today for this owner = cards whose first-ever
  # attempt by this owner happened in today's local window. Counting
  # review_count == 1 was wrong: a second "again" today pushed the card to 2
  # and stopped it counting, so the cap leaked toward more new cards exactly
  # when a learner was struggling. "No attempt by this owner before today" is
  # independent of how many times the card was rated since.
  def introduced_today
    attempts = ReviewAttempt.for_owner(owner)
    earlier_attempts = attempts
                       .where(reviewed_at: ...Date.current.beginning_of_day)
                       .select(:flashcard_id)

    attempts
      .where(reviewed_at: Date.current.all_day)
      .where.not(flashcard_id: earlier_attempts)
      .distinct
      .count(:flashcard_id)
  end
end
