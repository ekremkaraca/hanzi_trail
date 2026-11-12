require "test_helper"
require "tmpdir"

# Regression tests for Finding 26: db:prepare_solid guarded each schema dump
# with a single representative table, but the dumps load with force: :cascade
# (queue defines 11 tables). A partially-present schema would either be
# skipped (leaving tables missing) or loaded over (dropping existing rows).
# The guard must consider every table a dump defines and refuse partial loads.
class SolidSchemaBootstrapTest < ActiveSupport::TestCase
  # Minimal stand-in for an ActiveRecord connection: only table_exists? is
  # exercised, so a plain object keeps the test free of a database/mocking.
  class FakeConnection
    def initialize(existing)
      @existing = existing
    end

    def table_exists?(name)
      @existing.include?(name)
    end
  end

  def all_tables
    SolidSchemaBootstrap::SCHEMAS.flat_map do |rel|
      SolidSchemaBootstrap.tables_in(Rails.root.join(rel))
    end
  end

  def pending(connection, root: Rails.root)
    collected = []
    SolidSchemaBootstrap.new(connection: connection, root: root)
                        .each_pending_schema { |rel, tables| collected << [rel, tables] }
    collected
  end

  test "tables_in reads every table a dump defines, not just a representative" do
    assert_equal ["solid_cache_entries"], SolidSchemaBootstrap.tables_in(Rails.root.join("db/cache_schema.rb"))
    assert_equal ["solid_cable_messages"], SolidSchemaBootstrap.tables_in(Rails.root.join("db/cable_schema.rb"))

    queue = SolidSchemaBootstrap.tables_in(Rails.root.join("db/queue_schema.rb"))
    assert_includes queue, "solid_queue_jobs"
    assert_includes queue, "solid_queue_semaphores"
    assert_operator queue.size, :>, 1, "queue dump defines many tables; the guard must see them all"
  end

  test "a wholly absent schema is pending; a complete one is skipped" do
    fresh = pending(FakeConnection.new([]))
    assert_equal SolidSchemaBootstrap::SCHEMAS, fresh.map(&:first)

    assert_empty pending(FakeConnection.new(all_tables))
  end

  test "a partially-present queue schema aborts instead of dropping its rows" do
    # Cache complete, queue missing most tables but holding semaphores.
    existing = SolidSchemaBootstrap.tables_in(Rails.root.join("db/cache_schema.rb")) +
               ["solid_queue_semaphores"]

    error = assert_raises(SolidSchemaBootstrap::PartialSchemaError) do
      pending(FakeConnection.new(existing))
    end
    assert_match(/partial Solid schema/, error.message)
    assert_match(/solid_queue_semaphores/, error.message)
  end

  test "a present representative with missing siblings aborts instead of silently skipping" do
    # The old guard saw solid_queue_jobs and skipped, leaving 10 tables absent.
    existing = SolidSchemaBootstrap.tables_in(Rails.root.join("db/cache_schema.rb")) +
               SolidSchemaBootstrap.tables_in(Rails.root.join("db/cable_schema.rb")) +
               ["solid_queue_jobs"]

    assert_raises(SolidSchemaBootstrap::PartialSchemaError) do
      pending(FakeConnection.new(existing))
    end
  end

  test "a missing dump aborts with a clear error" do
    Dir.mktmpdir do |empty_root|
      assert_raises(SolidSchemaBootstrap::MissingSchemaError) do
        pending(FakeConnection.new([]), root: Pathname.new(empty_root))
      end
    end
  end
end
