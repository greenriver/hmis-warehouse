###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Batch service that sets one of IncomeFromAnySource, BenefitsFromAnySource, or InsuranceFromAnySource
# to 1 on IncomeBenefit records where the indicator is not 1 but at least one of its sources is 1.
# "Not 1" includes 0, 8, 9, 99, and NULL by design: a Yes source contradicts any other indicator value.
# Source columns, amounts, and totals are not changed.
#
# Scope-based usage (e.g. in an opt-in ImporterExtension):
#   Hmis::Hud::DataIntegrity::AnySourceIndicatorFixer.run!(scope: staging_scope, indicator: :IncomeFromAnySource, conflict_target: [:id, :importer_log_id])
#
# Console convenience:
#   Hmis::Hud::DataIntegrity::AnySourceIndicatorFixer.for_data_source!(data_source_id: ds_id, indicator: :IncomeFromAnySource)
#
class Hmis::Hud::DataIntegrity::AnySourceIndicatorFixer
  BATCH_SIZE = 1_000

  INDICATORS = {
    IncomeFromAnySource: GrdaWarehouse::Hud::IncomeBenefit::SOURCES.keys,
    BenefitsFromAnySource: GrdaWarehouse::Hud::IncomeBenefit::NON_CASH_BENEFIT_TYPES,
    InsuranceFromAnySource: GrdaWarehouse::Hud::IncomeBenefit::INSURANCE_TYPES,
  }.freeze

  # @param scope [ActiveRecord::Relation] the scope of IncomeBenefit(-like) records to process.
  # @param indicator [Symbol] a key of INDICATORS.
  # @param conflict_target [Array<Symbol>] unique key columns for upsert. Defaults to [:id],
  #   but configurable so that callers working with partitioned tables can pass a compound key.
  # @return [Integer] number of records that were updated
  def self.run!(scope:, indicator:, conflict_target: [:id])
    new(scope: scope, indicator: indicator, conflict_target: conflict_target).run!
  end

  # Convenience helper: run on all IncomeBenefits in a data source.
  # @param data_source_id [Integer] restrict to IncomeBenefits in this data source.
  # @param indicator [Symbol] a key of INDICATORS.
  # @return [Integer] number of records that were updated
  def self.for_data_source!(data_source_id:, indicator:)
    run!(scope: GrdaWarehouse::Hud::IncomeBenefit.where(data_source_id: data_source_id), indicator: indicator)
  end

  def initialize(scope:, indicator:, conflict_target: [:id])
    raise ArgumentError, "Unknown indicator: #{indicator.inspect}" unless INDICATORS.key?(indicator)

    @scope = scope
    @model_class = scope.klass
    @indicator = indicator
    @conflict_target = conflict_target
  end

  # @return [Integer] number of records that were updated
  def run!
    total_updated = 0

    candidate_scope.in_batches(of: BATCH_SIZE) do |batch|
      records = batch.to_a
      records.each do |record|
        record[@indicator] = 1
        # If this is a CSV importer staging record, recompute source_hash to keep it in sync.
        # The CSV importer uses this hash to detect changes between imports.
        record.set_source_hash if record.respond_to?(:set_source_hash)
      end
      next if records.empty?

      persist!(records)
      total_updated += records.size
    end

    Rails.logger.info "Set #{@indicator} to 1 on #{total_updated} IncomeBenefit records"
    total_updated
  end

  private

  def candidate_scope
    table = @model_class.arel_table
    not_yes = table[@indicator].eq(nil).or(table[@indicator].not_eq(1))
    any_source_yes = INDICATORS.fetch(@indicator).map { |source| table[source].eq(1) }.reduce(:or)
    @scope.where(not_yes).where(any_source_yes)
  end

  def persist!(records)
    result = @model_class.import( # import skips PaperTrail and timestamps
      records,
      validate: false,
      timestamps: false,
      on_duplicate_key_update: {
        conflict_target: @conflict_target,
        columns: update_columns,
      },
    )
    raise "error: #{result.failed_instances.inspect}" if result.failed_instances.any?
  end

  def update_columns
    columns = [@indicator]

    # Only refresh source_hash on records that support it (versioned CSV importer staging records)
    columns << :source_hash if @model_class.column_names.include?('source_hash')

    columns
  end
end
