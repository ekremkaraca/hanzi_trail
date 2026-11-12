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
    # load_tasks is NOT idempotent: it `load`s every .rake file each call, and
    # Rake appends a duplicate action block to an already-defined task. Loading
    # twice would run users:create twice per invoke (the second save then aborts
    # with "email already taken"). Load only if the tasks are not present yet.
    Rails.application.load_tasks unless Rake::Task.task_defined?("users:create")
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

    begin
      @task.invoke("trailing-space@example.com")
    rescue SystemExit => e
      # The task aborts (SystemExit) on a validation failure. An uncaught
      # SystemExit kills a parallel worker ("result not reported"); report it
      # as an ordinary assertion failure instead.
      flunk "users:create aborted unexpectedly: #{e.message}"
    end

    user = User.find_by(email_address: "trailing-space@example.com")
    assert user, "expected the curator account to be created"
    assert user.authenticate("correct horse battery "), "trailing space must survive"
    assert_not user.authenticate("correct horse battery"), "strip would have removed the space"
  end
end
