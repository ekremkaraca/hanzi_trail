require "test_helper"

class CharacterEntriesControllerTest < ActionDispatch::IntegrationTest
  test "should show character entry" do
    entry = character_entries(:one)

    get character_entry_path(entry)

    assert_response :success
    assert_select "h1", text: "网"
  end

  test "shows related flashcards for character entry" do
    # The Flashcard after_save relink callback creates the entries/joins.
    card = Flashcard.create!(
      character: "网络",
      pinyin: "wǎngluò",
      meaning: "network"
    )

    entry = CharacterEntry.find_by!(character: "网")

    get character_entry_path(entry)

    assert_response :success
    assert_select "a[href=?]", flashcard_path(card), text: /网络/
  end

  test "flashcard show links to character entries" do
    card = Flashcard.create!(
      character: "网络",
      pinyin: "wǎngluò",
      meaning: "network"
    )

    get flashcard_path(card)

    assert_response :success
    assert_select "a[href=?]", character_entry_path(CharacterEntry.find_by!(character: "网"))
  end

  test "entry write actions redirect anonymous visitors to sign-in" do
    entry = character_entries(:one)

    get edit_character_entry_path(entry)
    assert_redirected_to new_session_path

    patch character_entry_path(entry), params: { character_entry: { pinyin: "wǎng" } }
    assert_redirected_to new_session_path
    assert_nil entry.reload.pinyin

    assert_no_difference("CharacterEntry.count") do
      delete character_entry_path(entry)
    end
    assert_redirected_to new_session_path
  end

  test "curator sees edit and delete affordances on entry page" do
    sign_in_as users(:one)

    get character_entry_path(character_entries(:one))

    assert_response :success
    assert_select "a[href=?]", edit_character_entry_path(character_entries(:one)), text: "Edit character"
  end

  test "anonymous visitors do not see edit affordances on entry page" do
    get character_entry_path(character_entries(:one))

    assert_select "a[href=?]", edit_character_entry_path(character_entries(:one)), count: 0
  end

  test "curator edits and updates a character entry" do
    sign_in_as users(:one)
    entry = character_entries(:one)

    get edit_character_entry_path(entry)
    assert_response :success

    patch character_entry_path(entry), params: {
      character_entry: {
        pinyin: "wǎng",
        meaning: "net; web",
        radical: "糸 (58)",
        notes: "Silk threads woven into a net."
      }
    }

    assert_redirected_to character_entry_path(entry)
    entry.reload
    assert_equal "wǎng", entry.pinyin
    assert_equal "糸 (58)", entry.radical
    assert_equal "Silk threads woven into a net.", entry.notes
  end

  test "update keeps the character identity untouched" do
    sign_in_as users(:one)
    entry = character_entries(:one)

    patch character_entry_path(entry), params: {
      character_entry: { character: "换", pinyin: "wǎng" }
    }

    assert_response :redirect
    assert_equal "网", entry.reload.character
  end

  test "curator cannot destroy an entry a card still needs" do
    sign_in_as users(:one)
    # flashcards(:network) has character 网; fixture entry one is also 网, so the
    # card depends on it. Deleting it used to strip 网 from the card's breakdown
    # permanently — the controller must refuse instead.
    entry = character_entries(:one)
    card = flashcards(:network)
    card.flashcard_characters.create!(character_entry: entry, position: 0)

    # The adapter parameterizes the LIKE value (character LIKE $1), so match
    # the predicate shape, not the literal hanzi.
    like_scans = 0
    counter = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      like_scans += 1 if payload[:sql].include?("character LIKE")
    end

    assert_no_difference("CharacterEntry.count") do
      delete character_entry_path(entry)
    end

    assert_redirected_to character_entry_path(entry)
    # Exact count pins the message path: it must still carry the number.
    assert_equal "网 is still part of 1 card(s); delete or edit those cards first.",
                 flash[:alert]
    # Gate and message read the same rows now: one LIKE scan for both, not
    # deletable?'s none? plus required_by_cards.count (two scans).
    assert_equal 1, like_scans
    assert card.reload.persisted?
    assert_includes card.reload.character_entries, entry
  ensure
    ActiveSupport::Notifications.unsubscribe(counter) if counter
  end

  test "destroy re-checks required cards after locking the entry" do
    sign_in_as users(:one)
    entry = CharacterEntry.create!(character: "爱")
    card = flashcards(:network)

    # Simulate a card gaining the character between the request's first
    # look at the entry and the delete: the lock is the point where the
    # controller must re-read the dependency before destroying.
    original_lock = CharacterEntry.instance_method(:lock!)
    CharacterEntry.define_method(:lock!) do
      card.update_columns(character: "爱")
      original_lock.bind(self).call
    end

    begin
      assert_no_difference "CharacterEntry.count" do
        delete character_entry_path(entry)
      end
    ensure
      CharacterEntry.define_method(:lock!, original_lock)
    end

    assert_redirected_to character_entry_path(entry)
    assert_equal "爱 is still part of 1 card(s); delete or edit those cards first.",
                 flash[:alert]
    assert CharacterEntry.exists?(entry.id)
  end

  test "destroy reports a concurrent link instead of a 500" do
    sign_in_as users(:one)
    entry = CharacterEntry.create!(character: "鑫")

    # A link inserted after the lock is the remaining window; the database
    # refuses the delete and the controller must turn that into an alert.
    original_destroy = CharacterEntry.instance_method(:destroy!)
    CharacterEntry.define_method(:destroy!) do
      raise ActiveRecord::InvalidForeignKey, "stub concurrent link"
    end

    begin
      assert_no_difference "CharacterEntry.count" do
        delete character_entry_path(entry)
      end
    ensure
      CharacterEntry.define_method(:destroy!, original_destroy)
    end

    assert_redirected_to character_entry_path(entry)
    assert_match(/still part of a card/, flash[:alert])
    assert CharacterEntry.exists?(entry.id)
  end

  test "curator destroys an entry no card needs" do
    sign_in_as users(:one)
    entry = CharacterEntry.create!(character: "鑫")

    assert_difference("CharacterEntry.count", -1) do
      delete character_entry_path(entry)
    end

    assert_redirected_to flashcards_path
    assert_equal "Character was successfully deleted.", flash[:notice]
  end

  test "entry page withholds the delete affordance for an in-use entry" do
    sign_in_as users(:one)
    entry = character_entries(:one)
    card = flashcards(:network)
    card.flashcard_characters.create!(character_entry: entry, position: 0)

    get character_entry_path(entry)

    assert_response :success
    assert_select "form[action=?]", character_entry_path(entry), count: 0
    assert_includes response.body, "In use by the cards below"
  end

  test "entry page offers delete for an unused entry" do
    sign_in_as users(:one)
    entry = CharacterEntry.create!(character: "鑫")

    get character_entry_path(entry)

    assert_response :success
    assert_select "form[action=?]", character_entry_path(entry), count: 1
  end
end
