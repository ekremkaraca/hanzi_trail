class CardProgress < ApplicationRecord
  # Not-due is a progress concern: a card is only "due" for the owner whose
  # progress says so, and the same card can be due for one owner and not
  # another.
  class CardNotDueError < StandardError; end

  # Anonymous progress is a convenience, not an account: it slides one hour
  # past the last review and is purged after that. Users have no expiry.
  VISITOR_TTL = 1.hour

  belongs_to :flashcard
  belongs_to :user, optional: true

  # Exactly one owner: a user row has no visitor id, a visitor row has no
  # user. Both-nil and both-set are rejected before the check constraint.
  validates :visitor_id, presence: true, if: -> { user_id.nil? }
  validates :user_id, absence: true, if: -> { visitor_id.present? }
  validates :next_review_at, presence: true
  validates :difficulty, presence: true, inclusion: { in: Flashcard::DIFFICULTY_LEVELS }
  validates :ease, presence: true, numericality: { greater_than_or_equal_to: 1.3, less_than_or_equal_to: 2.5 }
  validates :success_streak, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :review_count, numericality: { greater_than_or_equal_to: 0 }

  # Visitor rows disappear from reads as soon as their window closes, even
  # before the purge task deletes them. User rows have no expiry.
  scope :active, -> { where("card_progresses.expires_at IS NULL OR card_progresses.expires_at > ?", Time.current) }
  scope :expired, -> { where(expires_at: ..Time.current) }

  # A new owner starts from the card's current state (seed defaults), not
  # from an empty schedule: adoption and first reviews both rely on this
  # copy-on-write so card content can stay the shared source of defaults.
  def self.seed_for(flashcard)
    new(
      flashcard: flashcard,
      ease: flashcard.ease,
      success_streak: flashcard.success_streak,
      review_count: flashcard.review_count,
      next_review_at: flashcard.next_review_at
    )
  end

  # Find or create the owner's progress row. The unique indexes make the
  # insert the arbiter: two concurrent first reviews race to save!, one wins
  # and the loser re-reads the winner's row instead of raising.
  def self.for_owner!(owner, flashcard)
    owner_attributes = owner.is_a?(User) ? { user_id: owner.id } : { visitor_id: owner.to_s }

    find_by(flashcard: flashcard, **owner_attributes) ||
      seed_for(flashcard).tap do |progress|
        progress.assign_attributes(owner_attributes)
        progress.expires_at = VISITOR_TTL.from_now if progress.visitor_id.present?
        progress.save!
      end
  rescue ActiveRecord::RecordNotUnique
    find_by!(flashcard: flashcard, **owner_attributes)
  end

  def owner_attributes
    { user_id: user_id, visitor_id: visitor_id }
  end
end
