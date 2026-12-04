class DueFlashcards
  # Daily ceiling on never-reviewed cards entering the queue. The importer's
  # date stagger spreads arrivals across months; this is the runtime governor
  # that keeps "today" a fixed-size choice no matter how much has accumulated
  # (bulk import, long break, many filters). Cards already in the SRS cycle
  # are never capped - repetitions must not be starved.
  NEW_CARDS_PER_DAY = 20

  def self.call(scope: Flashcard.all, new_cap: NEW_CARDS_PER_DAY)
    new(scope, new_cap).call
  end

  def initialize(scope, new_cap)
    @scope = scope
    @new_cap = new_cap
  end

  def call
    due = scope.due_for_review
    return due if new_cap.nil?

    # Reviewed cards pass freely; brand-new cards pass only within today's
    # remaining budget, oldest-due first (due_for_review's ordering).
    due.where(
      "flashcards.review_count > 0 OR flashcards.id IN (:admitted_new_ids)",
      admitted_new_ids: admitted_new_ids(due)
    )
  end

  private

  attr_reader :scope, :new_cap

  def admitted_new_ids(due)
    remaining = [ new_cap - introduced_today, 0 ].max
    return [] if remaining.zero?

    due.where(review_count: 0).limit(remaining).pluck(:id)
  end

  # New cards introduced today = cards whose first-ever attempt happened in
  # today's local window. Counting review_count == 1 was wrong: a second
  # "again" today pushed the card to 2 and stopped it counting, so the cap
  # leaked toward more new cards exactly when a learner was struggling.
  # "No attempt before today" is independent of how many times the card was
  # rated since, and it still excludes cards carried over from yesterday.
  def introduced_today
    earlier_attempts = ReviewAttempt
                       .where(reviewed_at: ...Date.current.beginning_of_day)
                       .select(:flashcard_id)

    ReviewAttempt
      .where(reviewed_at: Date.current.all_day)
      .where.not(flashcard_id: earlier_attempts)
      .distinct
      .count(:flashcard_id)
  end
end
