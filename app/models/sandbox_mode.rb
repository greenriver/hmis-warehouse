###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Marks an install running from a production snapshot. Integrations are
# disabled by SandboxMode::Scrubber and by network/IAM limits, not by checks here.
# Only the exact value "true" turns it on; ENV is read on every call.
module SandboxMode
  def self.enabled?
    ENV['SANDBOX_MODE'] == 'true'
  end

  def self.config_warnings
    warnings = []
    mode = ENV['SANDBOX_MODE']
    if enabled?
      warnings << 'SANDBOX_MODE is on: sandbox:scrub may run and the HMIS simulation schedule is off unless ENABLE_HMIS_SIMULATION=true'
    elsif mode.present?
      warnings << "SANDBOX_MODE is set to #{mode.inspect} and is ignored; only \"true\" enables sandbox mode"
    end

    domains = ENV['SANDBOX_EMAIL_ALLOWED_DOMAINS']
    if domains
      count = domains.split(',').map(&:strip).reject(&:blank?).size
      warnings << "SANDBOX_EMAIL_ALLOWED_DOMAINS is set: outgoing email is limited to #{count} allowed domain(s)"
    end
    warnings
  end
end
