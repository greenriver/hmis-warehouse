###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# The installation features an entry can name in `requires_features`, each mapped to the app's own
# check for it.
module Kb::InstallationFeatures
  CHECKS = {
    'hmis' => -> { HmisEnforcement.hmis_enabled? },
    'hmis_ce' => -> { HmisEnforcement.hmis_enabled? && Hmis::Ce.configuration.enabled? },
    'access_controls' => -> { User.anyone_using_acls? },
    'cas' => -> { GrdaWarehouse::Config.cas_enabled? },
  }.freeze

  def self.names
    CHECKS.keys
  end

  # Not memoized: the hmis_ce setting can change while the app runs.
  def self.enabled?(name)
    CHECKS.fetch(name).call
  end
end
