class AccountsController < ApplicationController
  def destroy
    user = Current.user

    User.transaction do
      ReviewAttempt.where(user: user).delete_all
      CardProgress.where(user: user).delete_all
      Session.where(user: user).delete_all
      user.destroy!
    end

    cookies.delete(:session_id)
    redirect_to root_path, notice: "Your account and progress were deleted."
  end
end
