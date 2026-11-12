# Decides which Solid Cache/Queue/Cable schema dumps still need loading.
# db:prepare only migrates the primary database; the solid trio ship as
# schema dumps that db:prepare_solid loads once. Every create_table in those
# dumps uses force: :cascade, so loading a dump DROPs each table it defines.
# The guard must therefore consider ALL of a dump's tables, not a single
# representative: loading over a partially-present schema would destroy
# existing rows, and skipping on one present table would leave the rest
# missing. Extracted from the rake task so the decision is testable.
class SolidSchemaBootstrap
  class Error < StandardError; end
  class MissingSchemaError < Error; end
  class PartialSchemaError < Error; end

  SCHEMAS = %w[db/cache_schema.rb db/queue_schema.rb db/cable_schema.rb].freeze

  def initialize(connection: ActiveRecord::Base.connection, root: Rails.root)
    @connection = connection
    @root = root
  end

  # Yields [relative_path, tables] for each dump that is wholly absent and
  # therefore safe to load. Skips dumps whose tables are all present. Raises
  # on a missing dump or a partially-present schema rather than risk data.
  def each_pending_schema
    SCHEMAS.each do |rel|
      path = @root.join(rel)
      raise MissingSchemaError, "missing #{rel} while bootstrapping Solid tables" unless path.exist?

      tables = self.class.tables_in(path)
      present = tables.select { |table| @connection.table_exists?(table) }
      next if present.size == tables.size

      if present.any?
        raise PartialSchemaError,
              "partial Solid schema in #{rel}: present [#{present.join(', ')}], " \
              "missing [#{(tables - present).join(', ')}]. Refusing to load " \
              "(force: :cascade would drop the present tables). Reconcile manually."
      end

      yield rel, tables
    end
  end

  # The table names a dump defines, read from the dump itself so the guard
  # can never drift from what loading it would actually create or drop.
  def self.tables_in(path)
    File.read(path).scan(/create_table "([^"]+)"/).flatten
  end
end
