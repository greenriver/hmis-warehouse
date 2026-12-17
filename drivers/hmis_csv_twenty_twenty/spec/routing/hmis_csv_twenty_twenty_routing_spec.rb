###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'FY2020 HMIS CSV routes', type: :routing do
  it 'routes the loaded data detail page' do
    expect(get: '/hmis_csv_twenty_twenty/loaded/1').to route_to(controller: 'hmis_csv_twenty_twenty/loaded', action: 'show', id: '1')
  end

  it 'does not route importer extensions' do
    expect(get: '/hmis_csv_twenty_twenty/importer_extensions/1/edit').not_to be_routable
    expect(put: '/hmis_csv_twenty_twenty/importer_extensions/1').not_to be_routable
  end

  it 'does not route importer restarts' do
    expect(put: '/hmis_csv_twenty_twenty/importer_restarts/1').not_to be_routable
  end
end
