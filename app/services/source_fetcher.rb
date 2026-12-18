# Downloads a maintained source file when the task that needs one was
# not given a path. "Download the dictionary first" is a dev workflow:
# a production machine has no shared disk, so the fetch has to happen
# inside the run itself.
#
# The block receives the fetched file — or a plain file path, which is
# passed through unchanged — and the tempfile disappears after the
# block, so a run cannot leave the source bytes behind. Connection and
# HTTP-status failures raise with the URL so a console run says what it
# was actually trying to read.
class SourceFetcher
  class FetchError < StandardError; end

  PINYIN_URL = "https://raw.githubusercontent.com/mozillazg/pinyin-data/master/pinyin.txt".freeze
  HSK_URL    = "https://raw.githubusercontent.com/drkameleon/complete-hsk-vocabulary/main/complete.json".freeze

  # Generous ceiling for a source dictionary; a response larger than this is
  # almost certainly the wrong URL, not a bigger vocabulary.
  MAX_BYTES = 50.megabytes

  def self.open(path_or_url, connection: nil, max_bytes: MAX_BYTES)
    return yield(path_or_url) unless url?(path_or_url)

    response = fetch(path_or_url, connection, max_bytes)
    tempfile = Tempfile.new("hanzitrail-source-", Rails.root.join("tmp").to_s)
    begin
      tempfile.write(response.body)
      # The block reads through its own file descriptor, which cannot see
      # bytes still parked in this handle's buffer.
      tempfile.flush

      yield tempfile.path
    ensure
      # close! runs even if write/flush raises, so a failed download cannot
      # leave the tempfile (and its bytes) behind.
      tempfile.close!
    end
  end

  def self.url?(value)
    value.start_with?("http://", "https://")
  end

  def self.fetch(url, connection, max_bytes)
    require "faraday"

    # Source data should not travel in plaintext; the maintained URLs are
    # https and a custom http:// argument is almost certainly a mistake.
    raise FetchError, "refusing plaintext download: #{url} (use https)" if url.start_with?("http://")

    connection ||= Faraday.new do |faraday|
      faraday.options.open_timeout = 10
      faraday.options.timeout = 120
    end

    response =
      begin
        connection.get(url)
      rescue Faraday::Error => e
        raise FetchError, "download failed: #{url} (#{e.message})"
      end

    raise FetchError, "download failed: #{url} (HTTP #{response.status})" unless response.status.between?(200, 299)

    raise FetchError, "download too large: #{url} (#{response.body.bytesize} bytes exceeds #{max_bytes})" if response.body.bytesize > max_bytes

    response
  end
  private_class_method :fetch
end
