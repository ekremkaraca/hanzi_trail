require "test_helper"

module Flashcards
  module Index
    class PaginationComponentTest < ViewComponent::TestCase
      test "renders previous and next links when both directions exist" do
        render_inline(PaginationComponent.new(
                        prev_url: "/flashcards?page=1",
                        next_url: "/flashcards?page=3"
                      ))

        assert_link "← Previous", href: "/flashcards?page=1"
        assert_link "Next →", href: "/flashcards?page=3"
      end

      test "hides the previous link on the first page" do
        render_inline(PaginationComponent.new(prev_url: nil, next_url: "/flashcards?page=2"))

        assert_no_link "← Previous"
        assert_link "Next →", href: "/flashcards?page=2"
      end

      test "hides the next link on the last page" do
        render_inline(PaginationComponent.new(prev_url: "/flashcards?page=2", next_url: nil))

        assert_link "← Previous", href: "/flashcards?page=2"
        assert_no_link "Next →"
      end

      test "renders nothing when there is only one page" do
        render_inline(PaginationComponent.new(prev_url: nil, next_url: nil))

        assert_no_selector "nav"
      end
    end
  end
end
