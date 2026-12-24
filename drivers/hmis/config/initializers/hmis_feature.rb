###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

Rails.application.config.queued_tasks[:hmis_check_constraints] = -> do
  Hmis::Tasks::CheckConstraints.check_hud_constraints
end

# Registered regardless of ENABLE_HMIS_API: every warehouse database has hmis_form_processors.
# Large installations get the index by hand before deploy; this builds it everywhere else.
# Remove with the class once rolled out.
Rails.application.config.queued_tasks[:hmis_form_processor_definition_index] = -> do
  Hmis::Tasks::BuildFormProcessorDefinitionIndex.run!
end

if ENV['ENABLE_HMIS_API'] == 'true'
  Rails.application.config.queued_tasks[:hmis_populate_cded_reporting_keys_2_2026] = -> do
    HmisDataCleanup::PopulateCdedReportingKeys20260216.populate!
  end
end
