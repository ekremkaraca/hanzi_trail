require "test_helper"
require "rake"

class UsersCreateTest < ActiveSupport::TestCase
  # io/console semantics: noecho yields the receiver; gets returns the typed
  # line including the Enter newline.
  class FakeStdin
    def initialize(line)
      @line = line
    end

    def noecho
      yield self
    end

    def gets
      @line
    end
  end

  setup do
    Rails.application.load_tasks
    @task = Rake::Task["users:create"]
    @task.reenable
    @original_stdin = $stdin
    @original_stdout = $stdout
    $stdout = StringIO.new # silence the prompt and confirmation
  end

  teardown do
    $stdin = @original_stdin
    $stdout = @original_stdout
    @task.reenable
  end

  test "interactive password keeps intentional trailing spaces" do
    $stdin = FakeStdin.new("correct horse battery \n")
    @task.invoke("trailing-space@example.com")

    user = User.find_by(email_address: "trailing-space@example.com")
    assert user, "expected the curator account to be created"
    assert user.authenticate("correct horse battery "), "trailing space must survive"
    assert_not user.authenticate("correct horse battery"), "strip would have removed the space"
  end
end
