require "json"
require "net/http"

module Stories
  # OpenAI-compatible chat-completions adapter, configured entirely through
  # env so the provider/model choice stays an operator decision. Tests inject
  # a client that responds to #post(uri, body, headers).
  class Provider
    class ConfigurationError < StandardError; end
    class ProviderError < StandardError; end

    DEFAULT_URL = "https://api.openai.com/v1/chat/completions".freeze
    TIMEOUT_SECONDS = 30

    def self.call(prompt)
      new.call(prompt)
    end

    def initialize(api_key: ENV.fetch("STORY_PROVIDER_API_KEY", nil),
                   model: ENV.fetch("STORY_PROVIDER_MODEL", "gpt-4o-mini"),
                   url: ENV.fetch("STORY_PROVIDER_URL", DEFAULT_URL),
                   client: HttpClient.new)
      @api_key = api_key
      @model = model
      @url = url
      @client = client
    end

    def call(prompt)
      raise ConfigurationError, "STORY_PROVIDER_API_KEY is not set" if @api_key.blank?

      response = @client.post(
        URI(@url),
        JSON.generate(
          model: @model,
          messages: [
            { role: "system", content: "You write very short Mandarin stories for vocabulary cards." },
            { role: "user", content: prompt }
          ],
          temperature: 0.7
        ),
        {
          "Authorization" => "Bearer #{@api_key}",
          "Content-Type" => "application/json"
        }
      )

      raise ProviderError, "story provider returned HTTP #{response.code}: #{response.body.to_s[0, 300]}" unless response.code.to_i.between?(200, 299)

      content = JSON.parse(response.body).dig("choices", 0, "message", "content")
      raise ProviderError, "story provider returned no text" if content.blank?

      content.strip
    rescue JSON::ParserError => e
      raise ProviderError, "story provider returned invalid JSON: #{e.message}"
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError => e
      raise ProviderError, "story provider request failed: #{e.class}: #{e.message}"
    end

    class HttpClient
      def post(uri, body, headers)
        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                            open_timeout: TIMEOUT_SECONDS,
                                            read_timeout: TIMEOUT_SECONDS) do |http|
          request = Net::HTTP::Post.new(uri, headers)
          request.body = body
          http.request(request)
        end
      end
    end
  end
end
