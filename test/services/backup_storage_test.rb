require "test_helper"

class BackupStorageTest < ActiveSupport::TestCase
  Object = Struct.new(:key, :last_modified)
  Page = Struct.new(:contents, :is_truncated, :next_continuation_token, keyword_init: true)

  class RecordingClient
    attr_reader :uploads, :deletes, :lists

    def initialize(pages: [])
      @pages = pages
      @uploads = []
      @deletes = []
      @lists = []
    end

    def put_object(args)
      @uploads << args
    end

    def list_objects_v2(args)
      @lists << args
      @pages.shift
    end

    def delete_objects(args)
      @deletes << args
    end
  end

  def with_backup_env
    saved = %w[R2_BUCKET R2_ENDPOINT R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY]
            .index_with { |key| ENV.fetch(key, nil) }
    ENV["R2_BUCKET"] = "test-bucket"
    ENV["R2_ENDPOINT"] = "https://r2.test"
    ENV["R2_ACCESS_KEY_ID"] = "test-key"
    ENV["R2_SECRET_ACCESS_KEY"] = "test-secret"
    yield
  ensure
    saved.each { |key, value| value ? ENV[key] = value : ENV.delete(key) }
  end

  teardown do
    BackupStorage.client = nil
  end

  test "upload! streams a gzipped dump under the backup key" do
    client = RecordingClient.new
    BackupStorage.client = client

    with_backup_env do
      io = StringIO.new("dump-bytes")
      assert_equal "backups/hanzitrail-20261205T120000Z.dump.gz",
                   BackupStorage.upload!("backups/hanzitrail-20261205T120000Z.dump.gz", io)

      upload = client.uploads.sole
      assert_equal "test-bucket", upload[:bucket]
      assert_equal "backups/hanzitrail-20261205T120000Z.dump.gz", upload[:key]
      assert_equal "application/gzip", upload[:content_type]
      assert_same io, upload[:body]
    end
  end

  test "prune! deletes only objects older than the cutoff" do
    stale = Object.new("backups/old.dump.gz", 31.days.ago)
    fresh = Object.new("backups/new.dump.gz", 1.day.ago)
    client = RecordingClient.new(
      pages: [ Page.new(contents: [ stale, fresh ], is_truncated: false) ]
    )
    BackupStorage.client = client

    with_backup_env do
      assert_equal 1, BackupStorage.prune!(prefix: "backups/", before: 30.days.ago)

      assert_equal "backups/", client.lists.sole[:prefix]
      delete = client.deletes.sole
      assert_equal [ { key: "backups/old.dump.gz" } ], delete.dig(:delete, :objects)
    end
  end

  test "prune! follows continuation tokens across pages" do
    client = RecordingClient.new(
      pages: [
        Page.new(contents: [ Object.new("backups/one.dump.gz", 31.days.ago) ], is_truncated: true, next_continuation_token: "page-2"),
        Page.new(contents: [ Object.new("backups/two.dump.gz", 32.days.ago), Object.new("backups/three.dump.gz", 1.day.ago) ], is_truncated: false)
      ]
    )
    BackupStorage.client = client

    with_backup_env do
      assert_equal 2, BackupStorage.prune!(prefix: "backups/", before: 30.days.ago)

      assert_equal([ nil, "page-2" ], client.lists.pluck(:continuation_token))
      assert_equal(2, client.deletes.sum { |call| call.dig(:delete, :objects).size })
    end
  end

  test "missing configuration fails loudly, naming the variable" do
    BackupStorage.client = nil

    with_backup_env do
      ENV.delete("R2_BUCKET")
      error = assert_raises(KeyError) { BackupStorage.upload!("backups/x.dump.gz", StringIO.new) }
      assert_match(/R2_BUCKET/, error.message)
    end
  end
end
