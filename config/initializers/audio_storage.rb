# Pre-rendered audio URLs are composed from R2_CDN_BASE when a card is read.
# Missing it is survivable (the review UI falls back to browser speech), but
# it means the render task's uploads are unreachable, so surface it at boot
# instead of discovering it from a broken player. Skip the image build's
# assets:precompile, which intentionally runs without runtime secrets.
Rails.application.config.after_initialize do
  next unless Rails.env.production?
  next if ENV["SECRET_KEY_BASE_DUMMY"].present?
  next if ENV["R2_CDN_BASE"].present?

  raise "R2_CDN_BASE is not set: pre-rendered audio URLs cannot be composed. " \
        "Set it in the production environment, or leave it unset deliberately " \
        "to rely on browser speech only."
end
