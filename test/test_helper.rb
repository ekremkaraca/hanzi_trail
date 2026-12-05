# Load and launch SimpleCov at the very top of your test helper
require "simplecov"

SimpleCov.merge_subprocesses true
SimpleCov.start "rails"

# Previous content of test helper now starts here
ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "test_helpers/session_test_helper"
# Enable component-level tests for UI now owned by ViewComponent classes.
require "view_component/test_case"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...

    # Records every SQL statement executed in the block. Used to guard
    # statements whose shape matters to non-Postgres engines (pgrust).
    def capture_sql
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        queries << payload[:sql] unless payload[:cached] || payload[:name] == "SCHEMA"
      end

      yield

      queries
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end
end
