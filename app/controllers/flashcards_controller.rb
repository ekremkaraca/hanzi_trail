class FlashcardsController < ApplicationController
  # Browsing and practice stay public; every write requires a curator.
  # `except:` (not `only:`) so future actions default to gated.
  allow_unauthenticated_access
  before_action :require_authentication, except: %i[index show]
  before_action :set_flashcard, only: %i[show edit update destroy]

  # The index is paginated: one page of cards per request,
  # with the filter parameters carried onto the page links.
  PER_PAGE = 50

  # ?page=999999999 still costs the database a walk over every skipped
  # row before returning an empty page, so deep pages clamp here. Far
  # above what the dataset can fill: 500 pages x 50 cards. The requested
  # page is also clamped to the last real page below, so the pager cannot
  # advertise "Page 500 of 84" or link Next to a page that clamps back.
  MAX_PAGE = 500

  def index
    # Count before slicing: the page ceiling depends on the result size,
    # and the summary/pager must agree with the rows actually rendered.
    @total_flashcard_count = filtered_cards.count
    @total_pages = [ (@total_flashcard_count.to_f / PER_PAGE).ceil, 1 ].max
    page = [ current_page, @total_pages ].min

    # Load one row past the page so the view can offer a
    # "Next" link, then hand the page exactly PER_PAGE cards.
    cards = filtered_cards
            # Codepoint order of the characters is meaningless to learners;
            # toneless pinyin (see pinyin_sort_key) approximates dictionary
            # order, with character as the deterministic tiebreaker.
            .order(:pinyin_sort_key, :character)
            .limit(PER_PAGE + 1)
            .offset((page - 1) * PER_PAGE)
            .to_a

    @flashcards = cards.first(PER_PAGE)
    @current_page = page
    # Issue 14: a result count and a "Page X of Y" indicator. The count
    # reuses the same filtered relation so it always matches the rows on
    # screen; an empty result still reads "Page 1 of 1".
    # Derive Next from the real page ceiling, not from the extra row: a
    # clamped request on the last page loads no 51st row, and a page past
    # the ceiling must not link to a page that clamps back to itself.
    @has_more_flashcards = page < @total_pages
  end

  def show; end

  def new
    authorize! Flashcard
    @flashcard = Flashcard.new
  end

  def edit
    authorize! @flashcard
  end

  def create
    authorize! Flashcard

    @flashcard = Flashcard.new(flashcard_params)

    if @flashcard.save
      redirect_to @flashcard, notice: "Flashcard was successfully created."
    else
      render :new, status: :unprocessable_content
    end
  rescue ActiveRecord::RecordNotUnique
    # Two curators creating the same character can both pass the uniqueness
    # validation; the loser's INSERT hits the unique index. Surface it as a
    # form error instead of a 500.
    @flashcard.errors.add(:character, :taken)
    render :new, status: :unprocessable_content
  end

  def update
    authorize! @flashcard

    if @flashcard.update(flashcard_params)
      redirect_to @flashcard, notice: "Flashcard was successfully updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @flashcard

    @flashcard.destroy
    redirect_to flashcards_url, notice: "Flashcard was successfully destroyed."
  end

  private

  # The shared filter chain behind the index page and its result count,
  # so the two can never drift apart.
  def filtered_cards
    Flashcard
      .all
      .by_source(QueryParam.scalar(params[:source]))
      .by_hsk_level(QueryParam.scalar(params[:hsk_level]))
      .by_category(QueryParam.scalar(params[:category]))
      .with_story_filter(QueryParam.scalar(params[:story_status]))
      .search(QueryParam.scalar(params[:query]))
  end

  # Page numbers arrive via the query string, so they are
  # scrubbed like every other untrusted value: anything below
  # 1 (or non-numeric) lands on the first page, anything past
  # MAX_PAGE clamps to the deepest page worth asking for.
  def current_page
    [ [ QueryParam.scalar(params[:page]).to_i, 1 ].max, MAX_PAGE ].min
  end

  def set_flashcard
    # QueryParam.scalar keeps an Array/Hash id (?id[]=1) from reaching find,
    # which would otherwise return a collection and 500 downstream.
    # The character links are preloaded because the show page renders both
    # the any?-guard and the ordered list from the same association.
    @flashcard = Flashcard
                 .includes(flashcard_characters: :character_entry)
                 .find(QueryParam.scalar(params.expect(:id)))
  end

  def flashcard_params
    params
      .expect(
        flashcard: %i[character
                      pinyin
                      meaning
                      story
                      category
                      components
                      literal_meaning
                      mnemonic
                      usage_note]
      )
  end
end
