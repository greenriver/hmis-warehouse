###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwentySix
  module Tasks
    class UpgradeRecurringExports
      include NotifierConfig

      def self.upgrade!
        exports = ::GrdaWarehouse::RecurringHmisExport.order(:id).filter { |e| e.options.present? && e.options['version'].to_i < 2026 }
        failed_ids = exports.reject { |export| upgrade_export(export) }.map(&:id)
        return if exports.empty?

        message = "Updated #{exports.count - failed_ids.count} recurring HMIS exports to 2026"
        message += ". Could not update #{failed_ids.count}, review in Sentry: #{failed_ids.join(', ')}" if failed_ids.any?
        send_single_notification(message, 'UpgradeRecurringExports')
      end

      # Returns false after reporting a failed save to Sentry, so one bad row doesn't stop the rest.
      private_class_method def self.upgrade_export(export)
        export.options = export.options.deep_dup.merge('version' => '2026')
        # RecurringHmisExport#should_run? reads updated_at for an export that has never run
        export.save!(touch: false)
        true
      rescue ActiveRecord::ActiveRecordError => e
        Sentry.capture_exception_with_info(
          e,
          "RecurringHmisExport #{export.id} could not be upgraded to 2026",
          { recurring_hmis_export_id: export.id },
        )
        false
      end
    end
  end
end
