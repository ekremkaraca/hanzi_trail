class Session < ApplicationRecord
  # Sign-in sessions are not permanent: the cookie may linger
  # on a device, but the server forgets a session once the
  # TTL elapses, so abandoned cookies become inert and old
  # rows can be purged (see the sessions:purge task).
  SESSION_TTL = 2.weeks

  belongs_to :user

  scope :active, -> { where("expires_at > ?", Time.current) }
  # NULL expiry means the row predates the TTL (or was written before the
  # column existed) and can never become active, so it is purgeable too.
  scope :expired, -> { where(expires_at: ..Time.current).or(where(expires_at: nil)) }
end
