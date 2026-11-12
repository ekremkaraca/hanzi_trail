module Flashcards
  module Index
    # Prev/next pager shared by the top and bottom of the index (#audit 14).
    # Purely presentational: the page component builds the URLs so the
    # active filters are carried along. Renders nothing on a single page.
    class PaginationComponent < ViewComponent::Base
      def initialize(prev_url: nil, next_url: nil)
        @prev_url = prev_url
        @next_url = next_url
      end

      def render?
        prev_url.present? || next_url.present?
      end

      private

      attr_reader :prev_url, :next_url
    end
  end
end
