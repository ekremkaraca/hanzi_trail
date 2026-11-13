require "test_helper"

module CharacterEntries
  class HeaderComponentTest < ViewComponent::TestCase
    test "displays character, pinyin, and meaning" do
      character_entry = character_entries(:one)
      character_entry.pinyin = "wǎng"
      character_entry.meaning = "network"

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_text "网"
      assert_text "wǎng"
      assert_text "network"
    end

    test "shows radical when present" do
      character_entry = character_entries(:one)
      character_entry.radical = "冂"

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_text "冂"
    end

    test "shows formatted notes when present" do
      character_entry = character_entries(:one)
      character_entry.notes = "A note about this character."

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_text "A note about this character."
    end

    test "provides fallback text when pinyin is missing" do
      character_entry = character_entries(:one)
      character_entry.pinyin = nil

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_text "Pinyin not added yet"
    end

    test "provides fallback text when meaning is missing" do
      character_entry = character_entries(:one)
      character_entry.meaning = nil

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_text "No meaning added yet."
      assert_no_text "Meaning:"
    end

    test "offers an Add meaning affordance to curators when meaning is missing" do
      character_entry = character_entries(:one)
      character_entry.meaning = nil
      Current.session = users(:one).sessions.create!(expires_at: Session::SESSION_TTL.from_now)

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_selector "a[href='#{Rails.application.routes.url_helpers.edit_character_entry_path(character_entry)}']", text: "Add meaning"
    ensure
      Current.session&.destroy!
      Current.session = nil
    end

    test "shows the primary reading with the alternates for a polyphonic character" do
      character_entry = character_entries(:one)
      character_entry.pinyin = "chóng,zhǎng"

      render_inline(HeaderComponent.new(character_entry: character_entry))

      assert_text "chóng"
      assert_text "also zhǎng"
    end
  end
end
