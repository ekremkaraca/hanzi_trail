# Nightly database backups in Cloudflare R2 (S3-compatible).
#
# Neon's free tier has no point-in-time restore, so the application owns
# its own retention: `db:backup` writes one pg_dump per day under
# `backups/` and prunes anything older than RETENTION. The existing R2
# bucket holds audio too; the prefix keeps the two sets apart, and prune
# only ever lists/deletes inside that prefix.
module BackupStorage
  RETENTION = 30.days

  def self.upload!(key, io)
    client.put_object(
      bucket: ENV.fetch("R2_BUCKET"),
      key: key,
      body: io,
      content_type: "application/gzip"
    )
    key
  end

  # Deletes backup objects under `prefix` last modified before `before`.
  # Returns the number deleted. Pagination matters once a year of dumps
  # accumulates; S3-compatible APIs cap a page at 1000 keys.
  def self.prune!(prefix:, before:)
    deleted = 0
    continuation_token = nil

    loop do
      params = { bucket: ENV.fetch("R2_BUCKET"), prefix: prefix }
      params[:continuation_token] = continuation_token if continuation_token
      page = client.list_objects_v2(**params)
      stale = page.contents.select { |object| object.last_modified < before }

      unless stale.empty?
        client.delete_objects(
          bucket: ENV.fetch("R2_BUCKET"),
          delete: { objects: stale.map { |object| { key: object.key } }, quiet: true }
        )
        deleted += stale.size
      end

      break unless page.is_truncated

      continuation_token = page.next_continuation_token
    end

    deleted
  end

  # Injectable for tests (a real client would need live credentials).
  def self.client=(replacement)
    @client = replacement
  end

  def self.client
    return @client if @client

    require "aws-sdk-s3"
    @client = Aws::S3::Client.new(
      endpoint: ENV.fetch("R2_ENDPOINT"),
      region: "auto",
      credentials: Aws::Credentials.new(
        ENV.fetch("R2_ACCESS_KEY_ID"),
        ENV.fetch("R2_SECRET_ACCESS_KEY")
      )
    )
  end
end
