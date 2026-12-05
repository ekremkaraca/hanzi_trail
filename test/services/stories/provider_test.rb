require "test_helper"

module Stories
  class ProviderTest < ActiveSupport::TestCase
    Response = Struct.new(:code, :body)

    test "returns the message content and sends the configured model" do
      captured = {}
      client = Object.new
      client.define_singleton_method(:post) do |_uri, body, headers|
        captured[:body] = JSON.parse(body)
        captured[:headers] = headers
        Response.new("200", JSON.generate(choices: [ { message: { content: "  我喝茶。 " } } ]))
      end

      text = Provider.new(api_key: "secret", model: "test-model", client: client).call("prompt")

      assert_equal "我喝茶。", text
      assert_equal "test-model", captured[:body]["model"]
      assert_equal "Bearer secret", captured[:headers]["Authorization"]
    end

    test "refuses to call without an API key" do
      error = assert_raises(Provider::ConfigurationError) do
        Provider.new(api_key: nil, client: Object.new).call("prompt")
      end

      assert_match "STORY_PROVIDER_API_KEY", error.message
    end

    test "reports a non-2xx response without leaking the key" do
      client = Object.new
      client.define_singleton_method(:post) { |_uri, _body, _headers| Response.new("500", "nope") }

      error = assert_raises(Provider::ProviderError) do
        Provider.new(api_key: "secret", client: client).call("prompt")
      end

      assert_match "HTTP 500", error.message
      assert_not_includes error.message, "secret"
    end

    test "reports invalid JSON from the provider" do
      client = Object.new
      client.define_singleton_method(:post) { |_uri, _body, _headers| Response.new("200", "not json") }

      assert_raises(Provider::ProviderError) do
        Provider.new(api_key: "secret", client: client).call("prompt")
      end
    end

    test "reports an empty completion" do
      client = Object.new
      client.define_singleton_method(:post) do |_uri, _body, _headers|
        Response.new("200", JSON.generate(choices: [ { message: { content: " " } } ]))
      end

      assert_raises(Provider::ProviderError) do
        Provider.new(api_key: "secret", client: client).call("prompt")
      end
    end
  end
end
