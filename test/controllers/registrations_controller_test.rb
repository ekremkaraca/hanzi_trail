require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "new renders the form" do
    get new_registration_path

    assert_response :success
    assert_select "form[action='#{registration_path}']"
  end

  test "create makes a learner, signs them in, and starts at review" do
    assert_difference -> { User.count }, 1 do
      post registration_path, params: { email_address: "new@example.com", password: "correct horse battery" }
    end

    user = User.find_by!(email_address: "new@example.com")
    assert user.learner?
    assert cookies[:session_id]
    assert_redirected_to review_path
  end

  test "create rejects a duplicate email without signing in" do
    post registration_path, params: { email_address: users(:one).email_address, password: "correct horse battery" }

    assert_response :unprocessable_content
    assert_select ".notice--danger", /already been taken/
    assert_nil cookies[:session_id]
  end

  test "create rejects a short password" do
    post registration_path, params: { email_address: "short@example.com", password: "short" }

    assert_response :unprocessable_content
    assert_select ".notice--danger", /too short/
  end
end
