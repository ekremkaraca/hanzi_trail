Rails.application.routes.draw do
  resource :session
  resource :registration, only: %i[new create]
  resource :account, only: :destroy
  get "privacy", to: "pages#privacy", as: :privacy
  resources :flashcards

  with_options only: :show do
    resource :review
    resource :stats
  end

  resources :character_entries, only: %i[show edit update destroy]

  # Audio keys contain slashes and a .mp3 extension — without format:
  # false, Rails eats the extension as a format segment and truncates
  # the key ("words/12-xiaoxiao.mp3" arrives as "words/12-xiaoxiao").

  patch "review/preferences", to: "reviews#preferences"
  patch "review/reset", to: "reviews#reset", as: :review_reset
  patch "review/:flashcard_id", to: "reviews#update", as: :review_flashcard

  get "up" => "rails/health#show", as: :rails_health_check

  root "home#index"
end
