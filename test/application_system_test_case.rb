require "test_helper"
require_relative "support/capybara_chrome_reset"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]

  # One browser per run: parallel workers would each pay a Chrome boot and
  # make the single journey flaky without buying coverage.
  parallelize(workers: 1)
end
