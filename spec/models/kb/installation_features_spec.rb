###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::InstallationFeatures, type: :model do
  it 'needs both HMIS and its CE setting for hmis_ce' do
    allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true)
    expect(described_class.enabled?('hmis_ce')).to be(false)

    AppConfigProperty.create!(key: 'hmis_ce/enabled', value: true)
    expect(described_class.enabled?('hmis_ce')).to be(true)

    allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(false)
    expect(described_class.enabled?('hmis_ce')).to be(false)
  end

  it 'turns on access_controls when any user has access controls' do
    allow(User).to receive(:anyone_using_acls?).and_return(false, true)

    expect(described_class.enabled?('access_controls')).to be(false)
    expect(described_class.enabled?('access_controls')).to be(true)
  end
end
