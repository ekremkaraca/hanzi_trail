require "test_helper"
require "rake"

class AudioRenderScopeTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks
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
