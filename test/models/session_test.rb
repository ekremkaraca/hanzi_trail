# test/models/session_test.rb
require "test_helper"

class SessionTest < ActiveSupport::TestCase
  # Covers the exact query the daily purge (`rake sessions:purge`, run by
  # the Fly scheduled machine) runs: expired rows go, active rows stay.
  test "the purge scope deletes only expired sessions" do
    expired = users(:one).sessions.create!(expires_at: 1.minute.ago)
    live = users(:one).sessions.create!(expires_at: Session::SESSION_TTL.from_now)

    # delete_all returns the number of rows removed, not their ids.
    assert_equal 1, Session.expired.delete_all
    assert_nil Session.find_by(id: expired.id)
    assert Session.find_by(id: live.id)
  end

  test "the purge scope includes sessions that never received an expiry" do
    # A NULL expires_at is not "active" but the range predicate skipped it,
    # so such rows were immortal and invisible to the daily purge.
    never = users(:one).sessions.create!(expires_at: nil)
    live = users(:one).sessions.create!(expires_at: Session::SESSION_TTL.from_now)

    assert_equal 1, Session.expired.delete_all
    assert_nil Session.find_by(id: never.id)
    assert Session.find_by(id: live.id)
  end
end
