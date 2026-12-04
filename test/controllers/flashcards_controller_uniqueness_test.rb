require "test_helper"

class FlashcardsControllerTest < ActionDispatch::IntegrationTest
  # The character uniqueness validation is a check-then-insert: two curators
  # creating the same character can both pass the check, and the loser's
  # INSERT hits the unique index. Simulate that lost race by making the
  # record's save raise RecordNotUnique (the exact error the index produces)
  # and assert the controller turns it into a form error, not a 500.
  test "create renders a form error when the character insert loses a uniqueness race" do
    sign_in_as users(:one)

    original_new = Flashcard.method(:new)
    Flashcard.define_singleton_method(:new) do |*args, **kwargs|
      card = original_new.call(*args, **kwargs)
      card.define_singleton_method(:save) do |**_options|
        raise ActiveRecord::RecordNotUnique, "stub insert race"
      end
      card
    end

    begin
      assert_no_difference "Flashcard.count" do
        post flashcards_url, params: {
          flashcard: { character: "测", pinyin: "cè", meaning: "to test", category: "general" }
        }
      end
    ensure
      Flashcard.define_singleton_method(:new, original_new)
    end

    assert_response :unprocessable_content
    assert_select ".notice--danger li", text: /already been taken/i
  end

  test "update renders a form error when the character update loses a uniqueness race" do
    sign_in_as users(:one)
    card = flashcards(:network)

    # Same lost-race simulation as create: the UPDATE hits the unique index
    # instead of the validation, and the edit form must show the error.
    original_save = Flashcard.instance_method(:save)
    Flashcard.define_method(:save) do |*|
      raise ActiveRecord::RecordNotUnique, "stub update race"
    end

    begin
      patch flashcard_url(card), params: { flashcard: { character: "算" } }
    ensure
      Flashcard.define_method(:save, original_save)
    end

    assert_response :unprocessable_content
    assert_select ".notice--danger li", text: /already been taken/i
  end
end
