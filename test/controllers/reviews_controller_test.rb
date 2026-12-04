# test/controllers/reviews_controller_test.rb

require "test_helper"

class ReviewsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Flashcard.update_all(next_review_at: 1.day.from_now)

    @flashcard = flashcards(:network)
    @flashcard.update!(next_review_at: 1.minute.ago)
  end

  test "should show review page" do
    get review_url

    assert_response :success
    assert_select "h1", "Review"
    assert_includes response.body, @flashcard.character
  end

  test "show filters by source" do
    flashcards(:hsk_one).update!(next_review_at: 1.minute.ago)

    get review_url(source: "hsk")

    assert_response :success
    assert_includes response.body, flashcards(:hsk_one).character
    assert_select ".review-character", text: @flashcard.character, count: 0
  end

  test "show filters by category" do
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago)

    get review_url(category: "technical")

    assert_response :success
    assert_includes response.body, @flashcard.character
    assert_select ".review-character", text: flashcards(:hsk_one).character, count: 0
  end

  test "should update flashcard review state" do
    @flashcard.update!(source: "hsk")

    assert_difference -> { @flashcard.reload.review_count }, 1 do
      patch review_flashcard_url(@flashcard), params: {
        review: { rating: "good" },
        source: "hsk",
        category: "technical"
      }
    end

    assert_redirected_to review_url(source: "hsk", category: "technical")
    assert_equal "good", @flashcard.reload.difficulty
    assert_operator @flashcard.next_review_at, :>, Time.current
  end

  test "update swaps the review page via turbo stream without a flash" do
    assert_difference -> { @flashcard.reload.review_count }, 1 do
      patch review_flashcard_url(@flashcard),
            params: { review: { rating: "good" } },
            headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :success
    assert_includes response.body, 'action="replace"'
    assert_includes response.body, 'target="review-page"'
    # The only due card was just rated: the swap must land on the completion state.
    assert_includes response.body, "Review session complete."
    assert_nil flash[:notice]
  end

  test "update turbo stream renders the next due card and updated counters" do
    flashcards(:hsk_one).update!(next_review_at: 1.minute.ago)

    patch review_flashcard_url(@flashcard),
          params: { review: { rating: "good" } },
          headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :success
    assert_includes response.body, flashcards(:hsk_one).character
    assert_includes response.body, "1 reviewed"
    assert_nil flash[:notice]
  end

  # REQUIRE_AUTH_FOR_REVIEWS gates the only endpoint that moves shared
  # card state; both directions are pinned so the flag can never
  # silently stop working (gate inverted) or silently break anonymous
  # practice (gate always on).
  test "anonymous review writes pass when REQUIRE_AUTH_FOR_REVIEWS is unset" do
    assert_not ReviewsController.writes_require_authentication?

    assert_difference -> { ReviewAttempt.count }, 1 do
      patch review_flashcard_url(@flashcard), params: { review: { rating: "good" } }
    end

    assert_redirected_to review_url
  end

  test "anonymous review writes bounce to sign-in when the flag is on" do
    ENV["REQUIRE_AUTH_FOR_REVIEWS"] = "1"

    assert_no_difference -> { ReviewAttempt.count } do
      patch review_flashcard_url(@flashcard), params: { review: { rating: "good" } }
    end

    assert_redirected_to new_session_path
    assert_equal "Sign in to edit content.", flash[:alert]
    assert_equal review_flashcard_path(@flashcard),
                 session[:return_to_after_authenticating]
  ensure
    ENV.delete("REQUIRE_AUTH_FOR_REVIEWS")
  end

  test "signed-in review writes pass when the flag is on" do
    ENV["REQUIRE_AUTH_FOR_REVIEWS"] = "1"
    sign_in_as users(:one)

    assert_difference -> { ReviewAttempt.count }, 1 do
      patch review_flashcard_url(@flashcard), params: { review: { rating: "good" } }
    end

    assert_redirected_to review_url
    assert_equal "Review saved.", flash[:notice]
  ensure
    ENV.delete("REQUIRE_AUTH_FOR_REVIEWS")
  end

  test "review writes past the rate limit are refused with an alert" do
    store = ActionController::Base.cache_store
    # NullStore keeps nothing, so no other test can trip a limit (Rails
    # skips limiting when increment returns nil), and Minitest 6 has no
    # stub - swap increment on the store and restore it afterwards.
    store.define_singleton_method(:increment) { |*| 61 }
    review_count = @flashcard.reload.review_count

    assert_no_changes -> { ReviewAttempt.count } do
      patch review_flashcard_url(@flashcard), params: {
        review: { rating: "good" }
      }
    end

    assert_redirected_to review_url
    assert_equal "Too many reviews, please slow down.", flash[:alert]
    assert_equal review_count, @flashcard.reload.review_count,
                 "a limited request must not mutate card state"
  ensure
    store.singleton_class.send(:remove_method, :increment) if store&.singleton_class&.method_defined?(:increment, false)
  end

  test "the rate limit counts review writes only, and passes them while under the limit" do
    store = ActionController::Base.cache_store
    calls = 0
    store.define_singleton_method(:increment) { |*| calls += 1 }

    get review_url
    assert_equal 0, calls, "reading the review page must not spend the budget"

    assert_difference -> { ReviewAttempt.count }, 1 do
      patch review_flashcard_url(@flashcard), params: {
        review: { rating: "good" }
      }
    end

    assert_equal 1, calls, "one write under the limit goes through and is counted"
    assert_equal "Review saved.", flash[:notice]
  ensure
    store.singleton_class.send(:remove_method, :increment) if store&.singleton_class&.method_defined?(:increment, false)
  end

  test "rate limits anonymous writes per visitor, not per client address" do
    store = ActionController::Base.cache_store
    counts = Hash.new(0)
    # Emulate a real counter store: NullStore in test keeps nothing, and
    # Minitest 6 has no stub.
    store.define_singleton_method(:increment) do |key, amount = 1, **|
      counts[key] += amount
    end
    other_visitor = open_session
    flashcards(:hsk_one).update!(next_review_at: 1.minute.ago)

    61.times do
      patch review_flashcard_url(@flashcard), params: { review: { rating: "good" } }
    end

    assert_equal "Too many reviews, please slow down.", flash[:alert]

    assert_difference -> { ReviewAttempt.count }, 1 do
      other_visitor.patch review_flashcard_url(flashcards(:hsk_one)), params: {
        review: { rating: "good" }
      }
    end
    assert_equal "Review saved.", other_visitor.flash[:notice],
                 "a second visitor on the same address must keep their own budget"
  ensure
    store.singleton_class.send(:remove_method, :increment) if store&.singleton_class&.method_defined?(:increment, false)
  end

  test "should redirect on invalid rating" do
    patch review_flashcard_url(@flashcard), params: {
      review: { rating: "invalid" }
    }

    assert_redirected_to review_url
  end

  test "should redirect when review param is missing" do
    patch review_flashcard_url(@flashcard)

    assert_redirected_to review_url
  end
  test "show displays remaining due count" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)
    flashcards(:hsk_one).update!(next_review_at: 2.minutes.ago)

    get review_url

    assert_response :success
    assert_includes response.body, "Cards remaining: 2"
  end
  test "show displays shortcut hints" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)

    get review_url

    assert_response :success
    assert_includes response.body, "Again · 1"
    assert_includes response.body, "Hard · 2"
    assert_includes response.body, "Good · 3"
    assert_includes response.body, "Easy · 4"
  end

  test "show wires keyboard shortcut handler" do
    get review_url

    assert_response :success
    assert_includes response.body, "keydown@window->review#handleKeydown"
    assert_includes response.body, "click->review#toggleAnswer"
  end

  test "show wires speak button to review character" do
    get review_url

    assert_response :success
    assert_includes response.body, "data-review-target=\"character\""
    assert_includes response.body, "data-action=\"click->review#speak\""
  end

  test "show renders review buttons that submit ratings to due card" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)

    get review_url

    assert_response :success
    assert_select "form[action=?][method=post]", review_flashcard_path(flashcards(:network)) do
      assert_select "input[name=_method][value=patch]", 4
      assert_select "input[name='review[rating]'][value=again]", 1
      assert_select "input[name='review[rating]'][value=hard]", 1
      assert_select "input[name='review[rating]'][value=good]", 1
      assert_select "input[name='review[rating]'][value=easy]", 1
    end
  end

  test "show displays empty state when no cards are due" do
    Flashcard.update_all(next_review_at: 1.day.from_now)

    get review_url

    assert_response :success
    assert_includes response.body, "No cards due right now"
    assert_select "a[href=?]", flashcards_path, text: "Browse flashcards"
  end

  test "show displays empty state for hsk queue when no hsk cards are due" do
    get review_url(source: "hsk")

    assert_response :success
    assert_includes response.body, "No HSK cards are due right now"
  end

  test "show displays empty state for technical queue when no technical cards are due" do
    Flashcard.where(category: "technical").update_all(next_review_at: 1.day.from_now)

    get review_url(category: "technical")

    assert_response :success
    assert_includes response.body, "No technical cards are due right now"
  end

  test "show displays empty state for an hsk level queue when no cards are due" do
    Flashcard.update_all(next_review_at: 1.day.from_now)

    get review_url(hsk_level: "new-3")

    assert_response :success
    assert_includes response.body, "No HSK 3 cards are due right now"
  end

  test "show displays review progress" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)

    get review_path

    assert_response :success
    assert_includes response.body, "0 reviewed"
    assert_includes response.body, "1 remaining"
  end

  test "review update increments reviewed count" do
    flashcard = flashcards(:network)
    flashcard.update!(next_review_at: 1.minute.ago)
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago)

    patch review_flashcard_path(flashcard),
          params: { review: { rating: "good" } }

    follow_redirect!

    assert_response :success
    assert_includes response.body, "1 reviewed"
  end

  test "counters written on an earlier day read as zero today" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago)

    # Review yesterday: the counter is stamped with that day.
    travel_to 1.day.ago do
      patch review_flashcard_path(flashcards(:network)),
            params: { review: { rating: "again" } }
    end

    # Today the queue still has a card (algorithm), and yesterday's
    # progress must not carry over.
    get review_path
    assert_includes response.body, "0 reviewed"
  end

  test "counters written today persist across requests" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago)

    patch review_flashcard_path(flashcards(:network)),
          params: { review: { rating: "again" } }

    get review_path
    assert_includes response.body, "1 reviewed"
  end

  test "legacy integer counters are treated as expired, not crashed on" do
    today = Date.current.to_s

    assert_equal 0, ReviewsController.counter_value(9, today),
                 "pre-schema Integer payload must read as 0"
    assert_equal 0, ReviewsController.counter_value(nil, today)
    assert_equal 0, ReviewsController.counter_value({ "c" => 5, "d" => Date.yesterday.to_s }, today)
    assert_equal 5, ReviewsController.counter_value({ "c" => 5, "d" => today }, today)
  end

  test "reviewed count is separated by review filters" do
    hsk_card = flashcards(:hsk_one)
    curated_card = flashcards(:network)

    hsk_card.update!(source: "hsk", next_review_at: 1.minute.ago)
    flashcards(:hsk_two).update!(source: "hsk", next_review_at: 1.minute.ago)
    curated_card.update!(source: "curated", next_review_at: 1.minute.ago)

    patch review_flashcard_path(hsk_card, source: "hsk"),
          params: { review: { rating: "good" } }

    get review_path(source: "hsk")
    assert_includes response.body, "1 reviewed"

    get review_path(source: "curated")
    assert_includes response.body, "0 reviewed"
  end

  test "show displays completion state after reviewing final card" do
    flashcard = flashcards(:network)
    flashcard.update!(next_review_at: 1.minute.ago)

    patch review_flashcard_path(flashcard),
          params: { review: { rating: "good" } }

    follow_redirect!

    assert_response :success
    assert_includes response.body, "Review session complete"
    assert_includes response.body, "You reviewed 1 card"
  end

  test "reviewed count does not collide between source and category with same value" do
    hsk_card = flashcards(:hsk_one)
    hsk_card.update!(next_review_at: 1.minute.ago)
    flashcards(:hsk_two).update!(next_review_at: 1.minute.ago)
    flashcards(:overdue_review).update!(category: "hsk", next_review_at: 1.minute.ago)

    patch review_flashcard_path(hsk_card, source: "hsk"),
          params: { review: { rating: "good" } }

    get review_path(source: "hsk")
    assert_includes response.body, "1 reviewed"

    get review_path(category: "hsk")
    assert_includes response.body, "0 reviewed"
  end

  test "reviewed count does not collide between source and story_status with same value" do
    card = flashcards(:hsk_one)
    card.update!(next_review_at: 1.minute.ago, source: "curated", story_status: "curated")
    flashcards(:hsk_two).update!(next_review_at: 1.minute.ago, source: "curated", story_status: "curated")

    patch review_flashcard_path(card, source: "curated"),
          params: { review: { rating: "good" } }

    get review_path(source: "curated")
    assert_includes response.body, "1 reviewed"

    get review_path(story_status: "curated")
    assert_includes response.body, "0 reviewed"
  end

  test "reviewed count does not collide between category and story_status with same value" do
    card = flashcards(:network)
    card.update!(next_review_at: 1.minute.ago, category: "missing")
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago, category: "missing")

    patch review_flashcard_path(card, category: "missing"),
          params: { review: { rating: "good" } }

    get review_path(category: "missing")
    assert_includes response.body, "1 reviewed"

    get review_path(story_status: "missing")
    assert_includes response.body, "0 reviewed"
  end

  test "reviewed count does not collide when multi-param combination differs from single param" do
    combined_card = flashcards(:network)
    combined_card.update!(
      next_review_at: 1.minute.ago,
      source: "curated",
      category: "hsk"
    )
    flashcards(:algorithm).update!(
      next_review_at: 1.minute.ago,
      source: "curated",
      category: "hsk"
    )

    patch review_flashcard_path(combined_card, source: "curated", category: "hsk"),
          params: { review: { rating: "good" } }

    get review_path(source: "curated", category: "hsk")
    assert_includes response.body, "1 reviewed"

    get review_path(source: "curated")
    assert_includes response.body, "0 reviewed"
  end

  test "blank parameter values share the unfiltered session" do
    card = flashcards(:network)
    card.update!(next_review_at: 1.minute.ago)
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago)

    patch review_flashcard_path(card),
          params: { review: { rating: "good" } }

    get review_path
    assert_includes response.body, "1 reviewed"

    get review_path(source: "")
    assert_includes response.body, "1 reviewed"

    get review_path(category: "")
    assert_includes response.body, "1 reviewed"

    get review_path(source: "", category: "", story_status: "")
    assert_includes response.body, "1 reviewed"
  end

  test "all three filter params produce distinct session keys from each other" do
    card = flashcards(:network)
    card.update!(
      next_review_at: 1.minute.ago,
      source: "curated",
      category: "curated",
      story_status: "curated"
    )
    flashcards(:algorithm).update!(
      next_review_at: 1.minute.ago,
      source: "curated",
      category: "curated",
      story_status: "curated"
    )
    flashcards(:overdue_review).update!(
      next_review_at: 1.minute.ago,
      story_status: "curated"
    )

    patch review_flashcard_path(card, source: "curated"),
          params: { review: { rating: "good" } }

    get review_path(source: "curated")
    assert_includes response.body, "1 reviewed"

    get review_path(category: "curated")
    assert_includes response.body, "0 reviewed"

    get review_path(story_status: "curated")
    assert_includes response.body, "0 reviewed"
  end

  test "show displays review progress text" do
    flashcards(:network).update!(next_review_at: 1.minute.ago)

    get review_path

    assert_response :success
    assert_includes response.body, "0 reviewed"
    assert_includes response.body, "1 remaining"
  end

  test "rejects rating for card with next_review_at in the future" do
    future_card = flashcards(:future_review)

    assert_no_difference -> { future_card.reload.review_count } do
      patch review_flashcard_url(future_card), params: {
        review: { rating: "good" }
      }
    end

    assert_redirected_to review_path
    assert_equal "This card is not due for review.", flash[:alert]
    assert future_card.reload.next_review_at > Time.current
    assert_equal "new", future_card.reload.difficulty
  end

  test "rejects rating when card is outside the current filter scope" do
    curated_card = flashcards(:network)
    curated_card.update!(next_review_at: 1.minute.ago)

    patch review_flashcard_url(curated_card, source: "hsk"),
          params: { review: { rating: "good" } }

    assert_redirected_to review_path(source: "hsk")
    assert_equal "That card is not in the current review filter.", flash[:alert]
  end

  # Regression: the write path resolved cards through the filter-only scope,
  # so PATCHing a card id bypassed the daily new-card cap that the read path
  # enforces.
  test "rejects rating a new card once the daily new-card cap is reached" do
    blocked = flashcards(:network)
    blocked.update!(next_review_at: 1.minute.ago, review_count: 0)

    DueFlashcards::NEW_CARDS_PER_DAY.times do |index|
      card = Flashcard.create!(
        character: "测#{index}",
        pinyin: "ce4 shi4 #{index}",
        meaning: "test #{index}",
        category: "technical",
        source: "hsk",
        hsk_level: "new-3"
      )
      card.update_columns(review_count: 1, next_review_at: 1.day.from_now)
      ReviewAttempt.create!(flashcard: card, rating: "good", reviewed_at: Time.current)
    end

    patch review_flashcard_path(blocked), params: { review: { rating: "good" } }

    assert_redirected_to review_path
    assert_equal "Daily new-card limit reached. Pick an HSK level to drill more.", flash[:alert]
    assert_equal 0, blocked.reload.review_count
  end

  test "redirects with an alert when saving the review fails validation" do
    flashcard = flashcards(:network)
    flashcard.update!(next_review_at: 1.minute.ago)

    # Simulate the scheduler's update!/create! raising
    # RecordInvalid inside its lock (Minitest 6 dropped
    # Object#stub, so swap call and restore afterwards).
    call = Review::Scheduler.instance_method(:call)
    Review::Scheduler.define_method(:call) do
      raise ActiveRecord::RecordInvalid, Flashcard.new
    end

    begin
      patch review_flashcard_path(flashcard),
            params: { review: { rating: "good" } }

      assert_redirected_to review_path
      assert_equal "Could not save the review. Try again.", flash[:alert]
    ensure
      Review::Scheduler.define_method(:call, call)
    end
  end

  test "reset route restarts the reviewed counter" do
    flashcard = flashcards(:network)
    flashcard.update!(next_review_at: 1.minute.ago)
    flashcards(:algorithm).update!(next_review_at: 1.minute.ago)

    patch review_flashcard_path(flashcard),
          params: { review: { rating: "good" } }

    follow_redirect!
    assert_includes response.body, "1 reviewed"

    patch review_reset_path
    follow_redirect!
    assert_includes response.body, "0 reviewed"
  end

  test "reset route preserves the active filter" do
    patch review_reset_path(source: "hsk")

    assert_redirected_to review_path(source: "hsk")
  end

  test "return-to-review session path excludes transient query params" do
    flashcards(:hsk_one).update!(next_review_at: 1.minute.ago)

    get review_path(source: "hsk", some_junk: "1")

    assert_equal review_path(source: "hsk"), session[:review_return_to]
  end

  test "saving preferences preserves filters" do
    patch review_preferences_path, params: {
      show_pinyin: "1",
      source: "hsk",
      story_status: "missing"
    }

    assert_redirected_to(
      review_path(
        source: "hsk",
        story_status: "missing"
      )
    )
  end

  test "review supports short story filter" do
    get review_path(story_status: "short")

    assert_response :success
  end

  test "review page includes explore link for current card" do
    get review_path

    assert_response :success
    assert_select "a[href=?]", flashcard_path(assigns(:flashcard)), text: "Explore card"
  end

  test "shows completion state after reviewing all due cards" do
    flashcard = flashcards(:network)
    flashcard.update!(next_review_at: 1.minute.ago)

    patch review_flashcard_path(flashcard),
          params: { review: { rating: "good" } }

    follow_redirect!

    assert_response :success
    assert_select ".review-empty-state"
  end

  # Regression: a raw non-String filter value (?source[]=x) or a NUL byte
  # (?source=%00) reached a String-only scope and 500ed the public review page.
  test "review page survives a NUL byte in every filter" do
    %i[source category].each do |key|
      get review_path(key => "a\u0000b")
      assert_response :success, "?#{key} with a NUL byte should render, got #{response.status}"
    end
  end

  test "review page treats a nested-hash filter as absent instead of 500ing" do
    # A hash reaches a String-only comparison (?source[a]=b); the array shape is
    # tolerated by `where`, the hash is not.
    get review_path(source: { "a" => "b" })

    assert_response :success
  end

  # Regression: the session key joined raw values with "&"/"=", so a category
  # value containing them produced the same key as a genuinely different filter
  # set and the two filters shared one progress counter.
  test "filters whose values contain & or = do not share a session key" do
    crafted = flashcards(:network)
    crafted.update!(next_review_at: 1.minute.ago, category: "a&source=hsk", source: "hsk")
    plain = flashcards(:algorithm)
    plain.update!(next_review_at: 1.minute.ago, source: "hsk", category: "a")

    patch review_flashcard_path(crafted, category: "a&source=hsk"),
          params: { review: { rating: "good" } }
    assert_equal 1, session[:review_sessions].size

    patch review_flashcard_path(plain, source: "hsk", category: "a"),
          params: { review: { rating: "good" } }

    assert_equal 2, session[:review_sessions].size,
                 "the crafted category collided with the {source: hsk, category: a} key"
  end

  # Regression: trimming used Hash#last, which raises NoMethodError. The raise
  # happened after the scheduler committed the rating, so the card advanced
  # and every later rating in that session 500ed.
  test "rating still succeeds once the session holds the limit of filter keys" do
    21.times { |index| patch review_reset_path(source: "f#{index}") }
    assert_equal 20, session[:review_sessions].size,
                 "reset should bound the filter-counter hash"

    patch review_flashcard_path(flashcards(:network)),
          params: { review: { rating: "good" } }

    assert_redirected_to review_path
    assert_equal "Review saved.", flash[:notice]
    assert_equal 20, session[:review_sessions].size
  end
end
