# One-time move from the pre-ownership world: the global SRS columns on
# flashcards and the ownerless review attempts belonged to the deck, not to a
# person. Attribute them to the oldest account (the curator), seed that
# account's progress from the card's current schedule, then put the shared
# columns back to factory defaults so new owners start clean.
class ProgressAdoption
  FACTORY_DEFAULTS = {
    ease: 2.5,
    success_streak: 0,
    review_count: 0,
    difficulty: "new"
  }.freeze

  def self.call(owner: User.order(:created_at, :id).first)
    raise ArgumentError, "no user account exists to adopt legacy progress" unless owner

    new(owner).call
  end

  attr_reader :owner

  def initialize(owner)
    @owner = owner
  end

  def call
    transaction do
      attempts = ReviewAttempt.where(user_id: nil).update_all(user_id: owner.id, updated_at: Time.current)

      seeded = 0
      legacy_cards.find_each do |card|
        next if CardProgress.exists?(user: owner, flashcard: card)

        CardProgress.seed_for(card).tap do |progress|
          progress.user = owner
          progress.save!
        end
        seeded += 1
      end

      reset = Flashcard.where.not(FACTORY_DEFAULTS)
                       .update_all(FACTORY_DEFAULTS.merge(next_review_at: Time.current, updated_at: Time.current))

      ReviewAttempt.connection.validate_check_constraint(:review_attempts, name: "review_attempts_owner_check")

      { attempts: attempts, seeded: seeded, reset: reset }
    end
  end

  private

  def legacy_cards
    Flashcard.where(
      "review_count > 0 OR id IN (SELECT flashcard_id FROM review_attempts)"
    )
  end

  def transaction(&)
    ActiveRecord::Base.transaction(&)
  end
end
