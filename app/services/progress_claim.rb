# A visitor who signs up or signs in should keep the hour of work they just
# did. Their rows become the account's, except where the account already has
# progress for that card: there the account's schedule wins and the anonymous
# row is dropped, so signing in can never move an existing account backwards.
class ProgressClaim
  def self.call(user:, visitor_id:)
    return { progresses: 0, attempts: 0 } if visitor_id.blank?

    new(user, visitor_id).call
  end

  attr_reader :user, :visitor_id

  def initialize(user, visitor_id)
    @user = user
    @visitor_id = visitor_id
  end

  def call
    ActiveRecord::Base.transaction do
      progresses = claim_progress
      attempts = ReviewAttempt.where(visitor_id: visitor_id)
                              .update_all(user_id: user.id, visitor_id: nil, updated_at: Time.current)
      { progresses: progresses, attempts: attempts }
    end
  end

  private

  def claim_progress
    claimed = 0
    CardProgress.where(visitor_id: visitor_id).find_each do |visitor_row|
      if CardProgress.exists?(user_id: user.id, flashcard_id: visitor_row.flashcard_id)
        visitor_row.destroy!
      else
        visitor_row.update!(user: user, visitor_id: nil)
        claimed += 1
      end
    end
    claimed
  end
end
