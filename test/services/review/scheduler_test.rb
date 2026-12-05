require "test_helper"

module Review
  class SchedulerTest < ActiveSupport::TestCase
    setup do
      @owner = users(:one)
      @progress = fresh_due_progress
      @flashcard = @progress.flashcard
      @initial_review_count = @flashcard.review_attempts.count
    end

    test "call successfully updates progress and creates an owned review attempt" do
      scheduler = Review::Scheduler.new(progress: @progress, rating: "good")

      freeze_time do
        assert_difference("ReviewAttempt.count", 1) do
          scheduler.call
        end

        @progress.reload

        # The owner's schedule moved; the shared card did not.
        assert @progress.next_review_at > Time.current
        assert_equal 1, @progress.review_count
        assert_equal "good", @progress.difficulty

        latest_attempt = @flashcard.review_attempts.last
        assert_equal "good", latest_attempt.rating
        assert_equal @owner, latest_attempt.user
        assert_nil latest_attempt.visitor_id
      end
    end

    test "call rolls back everything if creating the review attempt fails" do
      scheduler = Review::Scheduler.new(progress: @progress, rating: "good")

      original_due_date = @progress.next_review_at
      invalid_attempt = ReviewAttempt.new(flashcard: @flashcard, rating: "good", user: @owner)
      failing_attempts = Object.new
      failing_attempts.define_singleton_method(:create!) do |_attributes|
        raise ActiveRecord::RecordInvalid, invalid_attempt
      end

      # The scheduler reaches the card through progress.flashcard; pin that
      # instance so the stubbed association is the one it writes to.
      card = @progress.flashcard
      card.define_singleton_method(:review_attempts) { failing_attempts }
      @progress.define_singleton_method(:flashcard) { card }

      assert_no_difference("ReviewAttempt.count") do
        assert_raises(ActiveRecord::RecordInvalid) do
          scheduler.call
        end
      end

      @progress.reload
      assert_equal original_due_date, @progress.next_review_at
    end

    test "call rejects invalid ratings before mutating review state" do
      scheduler = Review::Scheduler.new(progress: @progress, rating: "invalid_rating")
      original_due_date = @progress.next_review_at

      assert_no_difference("ReviewAttempt.count") do
        # Invalid ratings are input errors, not transaction rollback scenarios.
        assert_raises(ArgumentError) do
          scheduler.call
        end
      end

      @progress.reload
      assert_equal original_due_date, @progress.next_review_at
    end

    test "call rejects a progress row that is not due yet" do
      @progress.update_columns(next_review_at: 1.day.from_now)

      assert_no_difference("ReviewAttempt.count") do
        assert_raises(CardProgress::CardNotDueError) do
          Review::Scheduler.new(progress: @progress, rating: "good").call
        end
      end
    end

    test "first-ever good schedules 3 days and starts the streak at 1" do
      freeze_time do
        progress = fresh_due_progress
        Review::Scheduler.new(progress: progress, rating: "good").call
        progress.reload

        # Interval keys off the PRE-update streak, so the first Good is the base.
        assert_equal 3.days.from_now.to_i, progress.next_review_at.to_i
        assert_equal 1, progress.success_streak
        assert_equal 2.5, progress.ease
      end
    end

    test "consecutive goods grow the interval 7.5d then 18.7d" do
      freeze_time do
        progress = fresh_due_progress

        Review::Scheduler.new(progress: progress, rating: "good").call
        # +1.minute slack so the not-due guard never trips on rounding.
        travel_to 3.days.from_now + 1.minute
        Review::Scheduler.new(progress: progress.reload, rating: "good").call
        progress.reload
        assert_in_delta 7.5.days, progress.next_review_at - Time.current, 1.minute

        travel_to progress.next_review_at + 1.minute
        Review::Scheduler.new(progress: progress.reload, rating: "good").call
        progress.reload
        assert_in_delta 18.75.days, progress.next_review_at - Time.current, 1.minute
      end
    end

    test "again resets the streak and floors ease descent" do
      freeze_time do
        progress = fresh_due_progress(ease: 1.35, success_streak: 4)
        Review::Scheduler.new(progress: progress, rating: "again").call
        progress.reload

        # Relearn is always the same minute; the lapse restarts the curve
        # so the next Good cannot multiply the pre-lapse streak.
        assert_equal 1.minute.from_now.to_i, progress.next_review_at.to_i
        assert_equal 0, progress.success_streak
        assert_equal 1.3, progress.ease.round(2)
      end
    end

    test "a lapse drops the next good back to the base interval" do
      freeze_time do
        # A mature card that slips must not jump from one minute to months:
        # this is the 180-day regression the soft reset allowed.
        progress = fresh_due_progress(ease: 2.5, success_streak: 7)

        Review::Scheduler.new(progress: progress, rating: "again").call
        travel_to progress.reload.next_review_at + 1.minute
        Review::Scheduler.new(progress: progress.reload, rating: "good").call
        progress.reload

        # Streak restarted at 0, so the Good is 3d * 2.3^0, not the cap.
        assert_in_delta 3.days, progress.next_review_at - Time.current, 1.minute
        assert_equal 1, progress.success_streak

        # A second lapse behaves the same way.
        travel_to progress.next_review_at + 1.minute
        Review::Scheduler.new(progress: progress.reload, rating: "again").call
        assert_equal 0, progress.success_streak
      end
    end

    test "hard freezes the streak and shrinks the interval" do
      freeze_time do
        progress = fresh_due_progress(success_streak: 2)
        Review::Scheduler.new(progress: progress, rating: "hard").call
        progress.reload

        # Interval keys off the NEW ease: 3d * 2.4^2 / 2.5 ~= 6.9d.
        # The streak must not have advanced.
        expected = 3.days * (2.4**2) / 2.5
        assert_in_delta expected, progress.next_review_at - Time.current, 1.minute
        assert_equal 2, progress.success_streak
        assert_equal 2.4, progress.ease.round(2)
      end
    end

    test "easy at streak zero stays under 4 days" do
      freeze_time do
        progress = fresh_due_progress(ease: 2.4)
        Review::Scheduler.new(progress: progress, rating: "easy").call
        progress.reload

        # 3d * 1.3 = 3.9d with the multiplier applied to the base streak.
        assert_in_delta 3.9.days, progress.next_review_at - Time.current, 1.minute
        assert_equal 1, progress.success_streak
        assert_equal 2.5, progress.ease.round(2)
      end
    end

    test "intervals cap at 180 days while the streak keeps growing" do
      freeze_time do
        progress = fresh_due_progress(ease: 2.5, success_streak: 10)
        Review::Scheduler.new(progress: progress, rating: "good").call
        progress.reload

        # 3d * 2.5^10 = ~29,000d unbounded; capped, but streak still advances.
        assert_equal 180.days.from_now.to_i, progress.next_review_at.to_i
        assert_equal 11, progress.success_streak
      end
    end

    test "ease recovers toward 2.5 through sustained easy presses" do
      freeze_time do
        progress = fresh_due_progress(ease: 1.3)

        Review::Scheduler.new(progress: progress, rating: "easy").call
        progress.reload
        assert_equal 1.4, progress.ease.round(2)

        # Ceiling: 2.45 + 0.1 clamps at 2.5, never past it.
        ceiling = fresh_due_progress(ease: 2.45)
        Review::Scheduler.new(progress: ceiling, rating: "easy").call
        ceiling.reload
        assert_equal 2.5, ceiling.ease
      end
    end

    test "rating does not mutate the shared flashcard schedule columns" do
      card = @progress.flashcard
      original = card.slice(:ease, :success_streak, :review_count, :difficulty)

      Review::Scheduler.new(progress: @progress, rating: "good").call

      assert_equal original, card.reload.slice(:ease, :success_streak, :review_count, :difficulty)
    end

    private

    # A due-now progress row for users(:one), seeded through the real model
    # path so the test exercises the same copy-on-write the app uses.
    def fresh_due_progress(ease: 2.5, success_streak: 0)
      card = Flashcard.create!(
        character: "测#{rand(1_000_000)}",
        pinyin: "cè",
        meaning: "test card"
      )
      progress = CardProgress.for_owner!(users(:one), card)
      progress.update_columns(
        ease: ease,
        success_streak: success_streak,
        review_count: 0,
        next_review_at: 1.minute.ago
      )
      progress
    end
  end
end

class SchedulerVisitorExpiryTest < ActiveSupport::TestCase
  test "a visitor review slides a one-hour expiry; a user review has none" do
    card = Flashcard.create!(character: "访", pinyin: "fǎng", meaning: "visit", next_review_at: 1.minute.ago)

    visitor = CardProgress.for_owner!("visitor-abc", card)
    Review::Scheduler.new(progress: visitor, rating: "good").call
    assert_in_delta 1.hour.from_now, visitor.reload.expires_at, 5.seconds

    user = CardProgress.for_owner!(users(:one), card)
    Review::Scheduler.new(progress: user, rating: "good").call
    assert_nil user.reload.expires_at
  end
end
