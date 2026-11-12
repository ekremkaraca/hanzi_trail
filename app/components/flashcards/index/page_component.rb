module Flashcards
  module Index
    class PageComponent < ViewComponent::Base
      def initialize(flashcards:, params:, current_page:, has_more:, total_count:, total_pages:)
        @flashcards = flashcards
        @params = params
        @current_page = current_page
        @has_more = has_more
        @total_count = total_count
        @total_pages = total_pages
      end

      private

      attr_reader :flashcards, :params, :current_page, :has_more, :total_count, :total_pages

      def any_flashcards?
        flashcards.any?
      end

      # The empty-state title keys off this, and the value is re-read from
      # the query string, so it gets the controllers' scalar guard: an
      # Array is absent, not a title key.
      def story_status
        QueryParam.scalar(params[:story_status])
      end

      def show_previous?
        current_page > 1
      end

      # "Page 2 of 86 · 4,273 cards" — the result count + page indicator
      # the index used to lack (#audit 14).
      def results_summary
        "Page #{current_page} of #{total_pages} · #{helpers.number_with_delimiter(total_count)} cards"
      end

      # URLs for the shared top/bottom pager; nil when that direction is
      # unavailable so the pager can hide the link (or itself).
      def prev_url
        helpers.flashcards_path(page_params(current_page - 1)) if show_previous?
      end

      def next_url
        helpers.flashcards_path(page_params(current_page + 1)) if has_more
      end

      # Keep the active filters on the page links so paging
      # does not reset them.
      def page_params(page)
        params
          .permit(:source, :hsk_level, :category, :story_status, :query)
          .merge(page: page)
      end
    end
  end
end
