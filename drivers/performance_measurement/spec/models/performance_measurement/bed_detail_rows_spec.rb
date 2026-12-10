###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PerformanceMeasurement::BedDetailRows, type: :model do
  let(:user) { create(:user) }
  let!(:open_project) { create(:hud_project, ProjectName: 'Open Shelter') }
  let!(:confidential_project) { create(:hud_project, ProjectName: 'Hidden Shelter', confidential: true) }
  let(:details) { [{ open_project.id.to_s => 1500 }, { confidential_project.id.to_s => 7 }, { '0' => 3 }] }

  it 'lists each project by the name the viewer may see, with its day count' do
    confidential_name = GrdaWarehouse::Hud::Project.confidential_project_name

    expect(described_class.new(user: user).rows(details)).to eq(
      [
        { 'project' => 'Open Shelter', 'days' => '1,500' },
        { 'project' => confidential_name, 'days' => '7' },
        { 'project' => confidential_name, 'days' => '3' },
      ],
    )
    expect(confidential_name).not_to eq('Hidden Shelter')
  end
end
