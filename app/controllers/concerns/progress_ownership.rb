# Resolves the owner of review state for the current request. Signed-in
# users own their progress; everyone else gets a stable, signed visitor id
# that is promoted to their account on sign-in (PR3 claim flow).
module ProgressOwnership
  extend ActiveSupport::Concern

  private

  def progress_owner
    Current.user || review_visitor_id
  end

  def review_visitor_id
    cookies.permanent.signed[:review_visitor_id] ||= SecureRandom.uuid
  end

  def claim_visitor_progress(user)
    ProgressClaim.call(user: user, visitor_id: cookies.signed[:review_visitor_id])
    cookies.delete(:review_visitor_id)
  end

  def progress_owner_attributes
    Current.user ? { user_id: Current.user.id } : { visitor_id: review_visitor_id }
  end
end
