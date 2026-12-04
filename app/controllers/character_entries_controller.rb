class CharacterEntriesController < ApplicationController
  allow_unauthenticated_access
  before_action :require_authentication, except: %i[show]
  before_action :set_character_entry, only: %i[show edit update destroy]

  def show
    @flashcard_characters =
      @character_entry.flashcard_characters
                      .includes(:flashcard)
                      .order(:position)
  end

  def edit
    authorize! @character_entry
  end

  def update
    authorize! @character_entry

    if @character_entry.update(character_entry_params)
      redirect_to @character_entry, notice: "Character was successfully updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    authorize! @character_entry

    # Refuse to delete an entry any card still needs: the card's character list
    # is derived from its character string and would be corrupted with no way to
    # repair it (see CharacterEntry#deletable?).
    #
    # The check and the delete are one transaction, and the entry is locked
    # before re-reading its cards. A concurrent relink inserts a
    # flashcard_characters row, which takes a key-share lock on this entry, so
    # the two serialize instead of letting a check-then-delete race strip a
    # hanzi from a card. The lock also makes the second read authoritative:
    # anything committed before it is visible.
    #
    # Load the required cards once: the gate and the alert message need the
    # same rows, and going through the relation twice (deletable? then
    # required_by_cards.count) ran the unindexable LIKE scan twice per
    # refused delete. deletable? itself - a none? check the view uses - stays
    # the model's answer for "is this safe to remove".
    CharacterEntry.transaction do
      @character_entry.lock!

      required = @character_entry.required_by_cards.to_a
      return redirect_to(@character_entry, alert: still_required_alert(required.size)) if required.any?

      @character_entry.destroy!
    end

    redirect_to flashcards_path, notice: "Character was successfully deleted."
  rescue ActiveRecord::InvalidForeignKey
    # A link inserted in the instant after the lock still reaches the
    # database, which refuses the delete. Report it instead of a 500.
    redirect_to @character_entry, alert: still_required_alert
  end

  private

  def still_required_alert(count = nil)
    part_of = count ? "#{count} card(s)" : "a card"
    "#{@character_entry.character} is still part of #{part_of}; " \
      "delete or edit those cards first."
  end

  def set_character_entry
    # QueryParam.scalar keeps an Array/Hash id from reaching find.
    @character_entry = CharacterEntry
                       .includes(flashcard_characters: :flashcard)
                       .find(QueryParam.scalar(params.expect(:id)))
  end

  def character_entry_params
    params
      .expect(character_entry: %i[pinyin meaning radical notes])
  end
end
