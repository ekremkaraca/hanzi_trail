# Capybara 3.40.0 clears storage with CDP `Storage.clearDataForOrigin` using
# `origin: "*"`. Chrome 158 validates that parameter as a URL and rejects the
# wildcard, so every system-test teardown failed with
# "invalid argument: * is not a valid URL".
#
# Navigate away and drop cookies instead: the Rails session is cookie-backed,
# so this restores test isolation without the rejected CDP call. Remove once
# Capybara sends a valid origin (or Chrome accepts the wildcard again).
module CapybaraChromeReset
  def reset!
    return unless @browser

    @browser.navigate.to("about:blank")
    @browser.manage.delete_all_cookies
  end
end

Capybara::Selenium::Driver::ChromeDriver.module_eval do
  prepend CapybaraChromeReset
end
