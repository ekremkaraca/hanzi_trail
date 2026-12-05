class RegistrationsController < ApplicationController
  include ProgressOwnership

  allow_unauthenticated_access only: %i[new create]
  rate_limit to: 10, within: 3.minutes, only: :create,
             with: -> { redirect_to new_registration_path, alert: "Too many sign-up attempts. Try again later." }

  def new
    @user = User.new
  end

  def create
    @user = User.new(registration_params.merge(role: "learner"))

    if @user.save
      start_new_session_for @user
      claim_visitor_progress(@user)
      redirect_to review_path, notice: "Welcome to HanziTrail."
    else
      render :new, status: :unprocessable_content
    end
  end

  private

  def registration_params
    {
      email_address: QueryParam.scalar(params[:email_address]),
      password: QueryParam.scalar(params[:password])
    }
  end
end
