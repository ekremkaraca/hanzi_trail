require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "roles are limited to learner and curator" do
    user = User.new(email_address: "role@example.com", password: "correct horse battery")

    user.role = "admin"
    assert_not user.valid?
    assert_includes user.errors[:role], "is not included in the list"

    %w[learner curator].each do |role|
      user.role = role
      assert user.valid?, "expected #{role} to be valid"
    end
  end

  test "predicates match the role" do
    assert users(:one).curator?
    assert_not users(:one).learner?
    assert users(:two).learner?
    assert_not users(:two).curator?
  end
end
