# Anonymous progress lives for one hour past its last review. A visitor may
# still have a live row on another card, so attempts are only dropped once the
# visitor has no active progress left at all.
class ProgressPurge
  def self.call
    expired = CardProgress.expired.where.not(visitor_id: nil)
    visitor_ids = expired.distinct.pluck(:visitor_id)
    active_ids = CardProgress.active.where(visitor_id: visitor_ids).distinct.pluck(:visitor_id)
    orphan_ids = visitor_ids - active_ids

    attempts = ReviewAttempt.where(visitor_id: orphan_ids).delete_all
    progresses = CardProgress.where(visitor_id: orphan_ids).delete_all

    { progresses: progresses, attempts: attempts }
  end
end
