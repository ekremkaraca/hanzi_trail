# Application-wide Content Security Policy.
#
# The app is fully same-origin: vendored Pure CSS, Propshaft-served JS
# (importmap), Stimulus, Turbo. No third-party scripts, fonts,
# or images. The one cross-origin resource is pre-rendered card audio
# from the R2 CDN (media-src below), so the policy stays tight:
#
# - script-src 'self': inline script tags (the importmap JSON and the
#   `import "application"` bootstrap) are covered by the per-request
#   nonce below, not by 'unsafe-inline'. importmap-rails attaches the
#   nonce automatically. 'unsafe-eval' was dropped together with
#   Alpine, its only consumer (x-data expressions compiled through
#   new Function); Stimulus and Turbo need no eval.
# - style-src 'self': the two former inline style attributes were moved
#   to .gap-lg / .scroll-x utilities so no style exceptions are needed.
# - img_src also allows data: for the brand icon and any inline SVG
#   data URIs.
# - media-src also allows the R2 CDN base: `new Audio(url)` in
#   review_controller.js fetches pre-rendered card audio cross-origin.
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.base_uri    :self
    policy.font_src    :self
    policy.img_src     :self, :data
    # Without media-src, `new Audio(url)` falls back to default-src 'self'
    # and the browser silently refuses every cross-origin R2 playback -
    # the pre-rendered path has no speechSynthesis fallback. Array() keeps
    # the directive valid when R2_CDN_BASE is unset (dev/test without R2).
    policy.media_src   :self, *Array(ENV.fetch("R2_CDN_BASE", nil))
    policy.object_src  :none
    policy.script_src  :self
    policy.style_src   :self
    policy.connect_src :self
    policy.form_action :self
  end

  # Per-request random nonce. The stock session-id generator from the Rails
  # template is unusable here: the cookie session is lazy and session.id is
  # "" for visitors who never touched a review action, producing an empty
  # nonce that leaves Turbo's injected progress-bar <style> blocked.
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  # style-src must be in the nonce list: Turbo's progress bar injects a
  # <style> element and stamps it with the nonce read from the
  # <meta name="csp-nonce"> tag. With only script-src listed, Rails leaves
  # that meta empty and the injected stylesheet is blocked (prod console
  # error at turbo.es2017-esm.js createStylesheetElement).
  config.content_security_policy_nonce_directives = %w[script-src style-src]
end
