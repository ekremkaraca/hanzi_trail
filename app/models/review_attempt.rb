class ReviewAttempt < ApplicationRecord
  RATINGS = Flashcard::REVIEW_RATINGS

  belongs_to :flashcard
  belongs_to :user, optional: true

  validates :rating, presence: true, inclusion: { in: RATINGS }
  validates :reviewed_at, presence: true
  # Historical rows written before ownership are ownerless and only ever
  # updated with update_columns during adoption; every new attempt goes
  # through the scheduler and carries exactly one owner.
  validates :visitor_id, presence: true, if: -> { user_id.nil? }
  validates :user_id, absence: true, if: -> { visitor_id.present? }

  before_validation :set_reviewed_at, on: :create

  scope :recent, -> { order(reviewed_at: :desc) }
  scope :today, -> { where(reviewed_at: Time.current.all_day) }
  scope :by_rating, ->(rating) { where(rating: rating) }
  scope :for_owner, ->(owner) { owner.is_a?(User) ? where(user_id: owner.id) : where(visitor_id: owner.to_s) }

  private

  def set_reviewed_at
    self.reviewed_at ||= Time.current
  end
end
