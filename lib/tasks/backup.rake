require "English"
require "fileutils"
require "tempfile"
require "zlib"

namespace :db do
  desc "Dump the database to R2 and prune backups older than 30 days"
  task backup: :environment do
    database_url = ENV["DATABASE_URL"].presence
    abort("db:backup: DATABASE_URL is required") unless database_url

    missing = %w[R2_BUCKET R2_ENDPOINT R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY].select { |name| ENV[name].blank? }
    abort("db:backup: missing #{missing.join(', ')}") if missing.any?

    dumped_at = Time.current.utc
    key = "backups/hanzitrail-#{dumped_at.strftime('%Y%m%dT%H%M%SZ')}.dump.gz"

    Tempfile.create([ "hanzitrail", ".dump" ]) do |raw|
      dumped = system(
        "pg_dump",
        "--format=custom",
        "--no-owner",
        "--no-privileges",
        "--file=#{raw.path}",
        database_url
      )
      abort("db:backup: pg_dump failed (exit #{$CHILD_STATUS.exitstatus})") unless dumped
      abort("db:backup: pg_dump produced an empty file") if File.empty?(raw.path)

      gzip_path = "#{raw.path}.gz"
      begin
        File.open(gzip_path, "wb") do |file|
          Zlib::GzipWriter.wrap(file) do |writer|
            raw.rewind
            IO.copy_stream(raw, writer)
          end
        end
        abort("db:backup: gzip produced an empty file") if File.empty?(gzip_path)

        File.open(gzip_path, "rb") { |file| BackupStorage.upload!(key, file) }
        puts "db:backup: uploaded #{key} (#{File.size(gzip_path)} bytes)"
      ensure
        FileUtils.rm_f(gzip_path)
      end
    end

    pruned = BackupStorage.prune!(prefix: "backups/", before: BackupStorage::RETENTION.ago)
    puts "db:backup: pruned #{pruned} backup(s) older than #{BackupStorage::RETENTION.inspect}"
  end
end
