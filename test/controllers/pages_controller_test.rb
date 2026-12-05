require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "privacy is public" do
    get privacy_path

    assert_response :success
    assert_select "h1", text: "Privacy"
  end
end
