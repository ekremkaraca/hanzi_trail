require "test_helper"

module Stories
  class GeneratorTest < ActiveSupport::TestCase
    setup do
      @card = flashcards(:hsk_one)
      @card.update_columns(story: nil, story_status: "missing")
      @scope = Flashcard.where(id: @card.id)
    end

    test "drafts a storyless card as draft, never curated" do
      report = Generator.call(scope: @scope, provider: fake_provider("我喝茶。"))

      assert_equal 1, report.drafted
      @card.reload
      assert_equal "我喝茶。", @card.story
      assert_equal "draft", @card.story_status
    end

    test "skips cards that already have a story" do
      @card.update_columns(story: "旧故事", story_status: "missing")

      report = Generator.call(scope: @scope, provider: fake_provider("新故事"))

      assert_equal 0, report.drafted
      assert_equal "旧故事", @card.reload.story
    end

    test "one provider error does not abort the batch" do
      other = flashcards(:hsk_two)
      other.update_columns(story: nil, story_status: "missing")
      blocked_character = @card.character
      provider = Object.new
      provider.define_singleton_method(:call) do |prompt|
        raise Provider::ProviderError, "boom" if prompt.include?(blocked_character)

        "第二个故事。"
      end

      report = Generator.call(scope: Flashcard.where(id: [ @card.id, other.id ]), provider: provider)

      assert_equal 1, report.drafted
      assert_equal 1, report.failed.size
      assert_equal "第二个故事。", other.reload.story
    end

    test "dry run neither calls the provider nor writes" do
      provider = Object.new
      provider.define_singleton_method(:call) { |_prompt| raise "should not be called" }
      output = StringIO.new

      report = Generator.call(scope: @scope, provider: provider, dry_run: true, output: output)

      assert_equal 0, report.drafted
      assert_nil @card.reload.story
      assert_includes output.string, "Write two or three short Mandarin sentences"
    end

    test "does not overwrite a story that appeared while the provider ran" do
      card = @card
      provider = Object.new
      provider.define_singleton_method(:call) do |_prompt|
        card.update_columns(story: "人工草稿")
        "机器草稿"
      end

      report = Generator.call(scope: @scope, provider: provider)

      assert_equal 0, report.drafted
      assert_equal 1, report.skipped
      assert_equal "人工草稿", @card.reload.story
    end

    private

    def fake_provider(text)
      Object.new.tap do |provider|
        provider.define_singleton_method(:call) { |_prompt| text }
      end
    end
  end
end
