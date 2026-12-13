require "active_record/connection_adapters/postgresql_adapter"

module PgHaMigrations
  # A table-name string carrying the resolved target of safe_remove_concurrent_index.
  # Keep it when a migration strategy normalizes the table name with #to_s.
  class IndexRemovalTable < String
    attr_reader :original_name, :index_name, :table

    def initialize(table_name, index_name, table)
      super(table_name)
      @original_name = table_name.dup.freeze
      @index_name = index_name.dup.freeze
      @table = table
    end

    def to_s
      self
    end
  end

  module ActiveRecordHacks
    module RemoveIndexWithLiteralName
      def remove_index(table_name, column_name = nil, **options)
        return super unless table_name.is_a?(PgHaMigrations::IndexRemovalTable)
        return super unless options[:name].to_s == table_name.index_name

        if table_name == table_name.original_name
          schema = table_name.table.schema
          table_name = table_name.table.fully_qualified_name
        else
          # Honor a strategy that redirects removal to a different table.
          schema, = extract_schema_qualified_name(table_name)
        end

        # Use Rails' option checks, but quote the index name as a single identifier
        # instead of reparsing dots and quotes as schema-qualified name syntax.
        if options[:if_exists]
          return unless index_exists?(table_name, column_name, **options)
          index_name = options[:name]
        else
          index_name = index_name_for_remove(table_name, column_name, options)
        end

        quoted_index = [schema, index_name].compact.map { |name| quote_column_name(name) }.join(".")
        execute "DROP INDEX #{index_algorithm(options[:algorithm])} #{'IF EXISTS ' if options[:if_exists]}#{quoted_index}"
      end
    end
  end
end

ActiveRecord::ConnectionAdapters::PostgreSQLAdapter.prepend(PgHaMigrations::ActiveRecordHacks::RemoveIndexWithLiteralName)
