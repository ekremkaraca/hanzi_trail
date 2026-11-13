require "test_helper"
require "rake"

class AudioRenderScopeTest < ActiveSupport::TestCase
  setup do
    # load_tasks is NOT idempotent: it `load`s every .rake file each call, and
    # Rake appends a duplicate action block to an already-defined task. Loading
    # twice would run the task twice per invoke. Load only if not present yet.
    Rails.application.load_tasks unless Rake::Task.task_defined?("audio:render")
    @task = Rake::Task["audio:render"]
    @task.reenable
    @original_stderr = $stderr
    $stderr = StringIO.new # capture the abort message
  end

  teardown do
    $stderr = @original_stderr
    @task.reenable
  end

  test "an unknown scope aborts instead of rendering the whole corpus" do
    assert_raises(SystemExit) { @task.invoke("hsk4") }
    assert_match(/Unknown scope/, $stderr.string)
  end

  test "a typo'd hsk3 aborts rather than silently widening to all" do
    assert_raises(SystemExit) { @task.invoke("hsK3") }
  end
end
