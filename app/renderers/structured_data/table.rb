###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module StructuredData
  # Flattens a hash, an array of hashes, or an array of arrays of hashes into table rows.
  # Values of any other shape are not tabular.
  class Table
    GROUP_KEY = 'group'

    attr_reader :value, :spec

    def initialize(value, spec: ColumnSpec::NONE)
      @value = value
      @spec = spec
    end

    # @return [Array<Hash{String=>Object}>, nil] nil when the value cannot be flattened
    def rows
      return @rows if defined?(@rows)

      @rows = flatten_value
    end

    def tabular?
      !rows.nil?
    end

    def record?
      value.is_a?(Hash)
    end

    # @return [Hash{String=>String}] ordered key => label
    def columns
      return {} unless tabular?

      keys = rows.flat_map(&:keys).uniq
      result = {}
      result[GROUP_KEY] = spec.labels.fetch(GROUP_KEY, 'Group') if keys.include?(GROUP_KEY)
      spec.labels.each { |key, label| result[key] = label if keys.include?(key) }
      keys.each { |key| result[key] ||= key.humanize }
      result
    end

    private

    def flatten_value
      case value
      when Hash
        scalar_row(value)&.then { |row| [row] }
      when Array
        return [] if value.empty?
        return flatten_hashes(value) if value.all?(Hash)
        return flatten_groups(value) if value.all?(Array)

        nil
      end
    end

    def flatten_hashes(hashes)
      result = hashes.map { |hash| scalar_row(hash) }
      result.include?(nil) ? nil : result
    end

    def flatten_groups(groups)
      return nil unless groups.all? { |group| group.all?(Hash) }

      result = groups.each_with_index.flat_map do |group, index|
        group.map { |hash| scalar_row(hash)&.then { |row| { GROUP_KEY => index + 1 }.merge(row) } }
      end
      result.include?(nil) ? nil : result
    end

    def scalar_row(hash)
      return nil if hash.values.any? { |v| v.is_a?(Array) || v.is_a?(Hash) }

      hash.transform_keys(&:to_s)
    end
  end
end
