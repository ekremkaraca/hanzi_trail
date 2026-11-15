require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # Fly terminates SSL before forwarding requests to Rails.
  config.assume_ssl = true

  # Keep Rails URL generation and cookies on HTTPS.
  config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  # config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT; the request-id tag comes from config/application.rb.
  config.logger = ActiveSupport::TaggedLogging.logger($stdout)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Single 256MB web machine: an in-process cache is plenty, and keeping it
  # off the database lets Neon scale to zero when idle (no Solid Cache reads).
  config.cache_store = :memory_store

  # No background jobs are enqueued. The async adapter keeps Active Job
  # in-process so nothing polls the database (Solid Queue was removed).
  config.active_job.queue_adapter = :async

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Set host to be used by links generated in mailer templates. Keep in sync
  # with config.hosts so reset links point at the real origin, not example.com.
  config.action_mailer.default_url_options = {
    host: ENV.fetch("APP_HOST", "hanzitrail.fly.dev"),
    protocol: "https"
  }

  # Specify outgoing SMTP server. Remember to add smtp/* credentials via bin/rails credentials:edit.
  # config.action_mailer.smtp_settings = {
  #   user_name: Rails.application.credentials.dig(:smtp, :user_name),
  #   password: Rails.application.credentials.dig(:smtp, :password),
  #   address: "smtp.example.com",
  #   port: 587,
  #   authentication: :plain
  # }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # DNS-rebinding / Host-header protection. An EMPTY config.hosts does NOT
  # reject hostile hosts — ActionDispatch::HostAuthorization short-circuits and
  # allows everything when its list is empty (probed: hosts=[] let
  # evil.example.com through with 200). The app is single-host on Fly, so pin
  # that host; override with APP_HOST when a custom domain is attached.
  config.hosts << ENV.fetch("APP_HOST", "hanzitrail.fly.dev")

  # The Fly health check must not be host-blocked (it is what the release
  # command waits on). Keep /up outside the check, matching the published path.
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
