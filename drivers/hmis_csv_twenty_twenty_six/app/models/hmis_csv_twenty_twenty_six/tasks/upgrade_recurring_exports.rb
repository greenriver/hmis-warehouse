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
        exports = ::GrdaWarehouse::RecurringHmisExport.all.filter { |e| e.options.present? && e.options['version'].to_i < 2026 }

        exports.each do |export|
          updated_options = export.options.deep_dup
          updated_options['version'] = '2026'
          export.update!(options: updated_options)
        end

        send_single_notification("Updated #{exports.count} recurring HMIS exports to 2026", 'UpgradeRecurringExports') if exports.any?
      end
    end
  end
end
