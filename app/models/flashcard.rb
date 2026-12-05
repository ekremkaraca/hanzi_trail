class Flashcard < ApplicationRecord
  class CardNotDueError < StandardError; end

  DIFFICULTY_LEVELS = %w[new again easy good hard].freeze
  REVIEW_RATINGS = %w[again easy good hard].freeze
  SOURCES = %w[curated hsk].freeze
  STORY_STATUSES = %w[missing draft curated].freeze
  SHORT_STORY_LENGTH = 80

  has_many :review_attempts, dependent: :destroy
  has_many :flashcard_characters, dependent: :destroy
  has_many :character_entries, through: :flashcard_characters

  validates :character, presence: true, uniqueness: true
  validates :pinyin, presence: true
  validates :meaning, presence: true
  validates :next_review_at, presence: true
  validates :source, presence: true, inclusion: { in: SOURCES }
  validates :difficulty, presence: true, inclusion: { in: DIFFICULTY_LEVELS }
  # Mirrors the flashcards_ease_range / success_streak check constraints;
  # clamping itself lives in Review::Scheduler so an invalid value is a
  # bug, not a user input path.
  validates :ease, presence: true, numericality: { greater_than_or_equal_to: 1.3, less_than_or_equal_to: 2.5 }
  validates :success_streak, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :story_status, presence: true, inclusion: { in: STORY_STATUSES }
  validates :review_count, numericality: { greater_than_or_equal_to: 0 }
  validates :meaning, length: { maximum: 500 }
  validates :story, length: { maximum: 2_000 }, allow_blank: true
  validates :components, length: { maximum: 1_000 }, allow_blank: true
  validates :literal_meaning, length: { maximum: 500 }, allow_blank: true
  validates :mnemonic, length: { maximum: 1_000 }, allow_blank: true
  validates :usage_note, length: { maximum: 1_000 }, allow_blank: true

  before_validation :set_initial_review_time, on: :create
  before_validation :sync_story_status, on: %i[create update]
  before_save :set_pinyin_sort_key

  # Deleting a card removes its join rows but leaves the CharacterEntry rows it
  # created stranded when no other card uses that hanzi (probed: destroying a
  # two-hanzi card grew the orphan set). Entries are derived data, so prune the
  # ones this card was the last user of.
  after_destroy :prune_orphaned_character_entries
  # Curators can now edit cards, so the character-entry links must follow
  # the character. Runs on create too (saved_change_to_character? is true
  # for new records), replacing the explicit CharacterLinker calls that
  # the importer used to make.
  after_save :relink_characters, if: :saved_change_to_character?

  scope(:due_for_review, lambda {
    where(next_review_at: ..Time.current).order(:next_review_at, :id)
  })

  # Enum-backed filters ignore an unknown value rather than filtering to an
  # impossible row set, so ?source=bogus behaves like ?story_status=bogus (both
  # show everything) instead of one showing all and the other showing nothing
  # (probed inconsistency). hsk_level and category are open-ended data, so they
  # always match literally — a level that is not imported yet legitimately
  # returns no cards.
  scope :by_source, ->(source) { SOURCES.include?(source) ? where(source: source) : all }
  scope :by_hsk_level, ->(hsk_level) { hsk_level.present? ? where(hsk_level: hsk_level) : all }
  scope :by_category, ->(category) { category.present? ? where(category: category) : all }
  scope :by_story_status, ->(story_status) { STORY_STATUSES.include?(story_status) ? where(story_status: story_status) : all }

  scope :search, lambda { |query|
    if query.present?
      where(
        "character ILIKE :query
        OR pinyin ILIKE :query
        OR meaning ILIKE :query
        OR category ILIKE :query",
        query: "%#{sanitize_sql_like(query)}%"
      )
    else
      all
    end
  }

  scope :missing_story, lambda {
    where(story_status: "missing")
  }

  scope :draft_story, lambda {
    where(story_status: "draft")
  }

  scope :curated_story, lambda {
    where(story_status: "curated")
  }

  scope :short_story, lambda {
    where.not(story: [ nil, "" ]).where("LENGTH(story) < ?", SHORT_STORY_LENGTH)
  }

  # Toneless lowercase pinyin used for browse ordering; see the migration
  # note on why raw pinyin sorts wrong under the default collation.
  def self.normalize_pinyin(pinyin)
    pinyin.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.strip
  end

  # "new-3" -> "HSK 3" (the 3.0 scheme is the default learners see);
  # shared by the index filter options and the row badges so both speak
  # with one voice.
  def self.hsk_level_label(level)
    scheme, number = level.split("-", 2)
    case scheme
    when "new" then "HSK #{number}"
    when "old" then "HSK 2.0 (#{number})"
    else level.humanize
    end
  end

  def story_missing?
    story_status == "missing"
  end

  def story_draft?
    story_status == "draft"
  end

  def story_curated?
    story_status == "curated"
  end

  def short_story?
    # Under 80 chars is probably too short to be a useful mnemonic/story.
    story.to_s.length.positive? && story.to_s.length < SHORT_STORY_LENGTH
  end

  def self.with_story_filter(value)
    case value
    when "short"
      short_story
    when *STORY_STATUSES
      by_story_status(value)
    else
      all
    end
  end

  # Public audio URL: the key is stored per card, the CDN base
  # (R2_CDN_BASE) is env config composed at read time, so re-pointing
  # the CDN is an env change, never a data migration. Nil until the
  # audio:render task covers the card — the review UI falls back to
  # browser speechSynthesis for uncovered cards.
  def audio_url
    AudioStorage.public_url(audio_key) if audio_key
  end

  # Aggregate per call: one SELECT MAX over this card's attempts. Safe on
  # a single-card page (the show view, its only caller today); looping it
  # over a list would be one query per card, so list views should select
  # the maximum grouped by flashcard_id instead of calling this.
  def last_reviewed_at
    review_attempts.maximum(:reviewed_at)
  end

  # DRY: shared ordered association used by flashcard show and review answer views.
  # When the association is already loaded (preloaded or hydrated via
  # preload_character_links!) sorting happens in memory instead of re-querying.
  def ordered_characters
    return flashcard_characters.sort_by(&:position) if flashcard_characters.loaded?

    flashcard_characters.includes(:character_entry).order(:position)
  end

  # True when the card has at least one character link. Uses the loaded
  # association when available so repeated view checks (tab visibility +
  # tab content) cost zero extra queries after preload_character_links!.
  def character_links?
    if flashcard_characters.loaded?
      flashcard_characters.any?
    else
      flashcard_characters.exists?
    end
  end

  # Hydrates flashcard_characters (with entries) for exactly this card so
  # the review answer tabs render from memory. Idempotent.
  def preload_character_links!
    return if flashcard_characters.loaded?

    association(:flashcard_characters).target =
      flashcard_characters.includes(:character_entry).order(:position).to_a
    association(:flashcard_characters).loaded!
  end

  private

  def set_pinyin_sort_key
    self.pinyin_sort_key = self.class.normalize_pinyin(pinyin)
  end

  def relink_characters
    CharacterLinker.call(self)
  end

  # after_destroy runs once dependent: :destroy has removed this card's join
  # rows, so any entry this card used that now has no links was used only by
  # this card. The character list is derived from `character` (CharacterLinker
  # links exactly the unique hanzi of that string), so this does not depend on
  # callback ordering; scoping to those chars keeps pre-existing orphans from
  # fixtures or earlier deletes untouched. NOT IN rather than where.missing:
  # pgrust rejects the LEFT JOIN subquery generated by the latter.
  def prune_orphaned_character_entries
    linked = character.to_s.each_char.uniq
    return if linked.empty?

    CharacterEntry
      .where(character: linked)
      .where.not(id: FlashcardCharacter.select(:character_entry_id))
      .delete_all
  end

  def set_initial_review_time
    self.next_review_at ||= Time.current
  end

  def sync_story_status
    return if story_status.present? && !will_save_change_to_story?
    return if will_save_change_to_story_status?
    # A draft stays a draft when only its story text is edited; promotion to
    # curated is an explicit curation step, never a side effect of saving.
    return if story_status == "draft" && story.present?

    self.story_status = story.present? ? "curated" : "missing"
  end
end
