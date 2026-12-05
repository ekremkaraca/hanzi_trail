class PagesController < ApplicationController
  allow_unauthenticated_access only: :privacy

  def privacy; end
end
