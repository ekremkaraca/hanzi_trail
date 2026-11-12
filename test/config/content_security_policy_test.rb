# Regression test for Finding 24: the pre-rendered audio feature shipped
# behind a CSP that blocked it. `new Audio(url)` (review_controller.js)
# is governed by media-src, which falls back to default-src 'self' when
# unset - so every cross-origin R2 CDN URL was silently refused by the
# browser, and that code path has no speechSynthesis fallback.
#
# The policy block runs ONCE, when config.content_security_policy receives
# it at boot, so stubbing ENV around a request cannot change the served
# header. Like production_host_authorization_test.rb, this boots a
# subprocess, re-runs the real initializer under a controlled ENV, and
# asserts the rendered policy for both branches.
require "test_helper"

class ContentSecurityPolicyTest < ActiveSupport::TestCase
  SCRIPT = <<~RUBY.freeze
    initializer = Rails.root.join("config/initializers/content_security_policy.rb").to_s
    ENV["R2_CDN_BASE"] = "https://cdn.example.test"
    load initializer
    puts "with_cdn=\#{Rails.application.config.content_security_policy.build}"
    ENV.delete("R2_CDN_BASE")
    load initializer
    puts "without_cdn=\#{Rails.application.config.content_security_policy.build}"
  RUBY

  test "media-src allows the R2 CDN base when configured and stays valid when not" do
    out = IO.popen(
      [ Rails.root.join("bin/rails").to_s, "runner", "-" ],
      "r+", err: File::NULL
    ) do |io|
      io.write(SCRIPT)
      io.close_write
      io.read
    end

    assert_match(%r{with_cdn=.*media-src 'self' https://cdn\.example\.test}, out,
                 "pre-rendered audio is fetched cross-origin; media-src must allow the CDN")
    assert_match(/without_cdn=.*media-src 'self';/, out,
                 "the directive must stay valid when R2_CDN_BASE is unset")
  end
end
