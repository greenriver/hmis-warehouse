###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::Aggregated
  class Base
    include HmisCsvImporter::HmisCsv

    attr_accessor :importer_log, :date_range

    def initialize(importer_log:, date_range:, version:)
      @importer_log = importer_log
      @date_range = date_range
      @current_version = version
    end

    # Hook run before any aggregator step; override to set up aggregate tables.
    def prepare!
    end

    # Hook run after ingest, before the warehouse is rebuilt; override to clean up rows ingest left behind.
    def after_ingest!
    end

    # Hook to narrow the warehouse rows of a staged class that ingest may soft-delete; override to keep rows.
    def narrow_deletable_scope(_klass, scope)
      scope
    end

    def aggregate!
      raise 'aggregate! must be implemented'
    end

    def self.description
      name.split('::').last.underscore.humanize
    end

    def self.associated_model
      # NOTE: This assumes an enable contains a single element
      enable[:import_aggregators].keys.first
    end

    def self.checked?(data_source)
      # NOTE: This assumes an enable contains a single element
      enabled_key = enable[:import_aggregators].keys.first
      (data_source[:import_aggregators] || {})[enabled_key.to_s]&.include?(enable[:import_aggregators][enabled_key].first) || false
    end
  end
end
