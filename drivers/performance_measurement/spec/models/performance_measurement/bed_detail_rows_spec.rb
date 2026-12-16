###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PerformanceMeasurement::BedDetailRows, type: :model do
  let(:user) { create(:acl_user) }
  let(:role_permissions) { { can_view_projects: true, can_view_assigned_reports: true } }
  let(:collection) { create(:collection) }
  let!(:open_project) { create(:hud_project, ProjectName: 'Open Shelter') }
  let!(:confidential_project) { create(:hud_project, ProjectName: 'Hidden Shelter', confidential: true) }
  let!(:inaccessible_project) { create(:hud_project, ProjectName: 'Other Agency Shelter') }
  let(:confidential_name) { GrdaWarehouse::Hud::Project.confidential_project_name }
  let(:rows) { described_class.new(user: user) }

  before do
    Collection.maintain_system_groups
    collection.set_viewables({ projects: [open_project.id, confidential_project.id] })
    setup_access_control(user, create(:role, **role_permissions), collection)
  end

  it 'names a project the viewer can report on, with its delimited day count' do
    expect(rows.rows([{ open_project.id.to_s => 1500 }])).to eq([{ 'project' => 'Open Shelter', 'days' => '1,500' }])
  end

  it 'shows the confidential name for a project the viewer cannot report on' do
    expect(rows.rows([{ inaccessible_project.id.to_s => 7 }])).to eq([{ 'project' => confidential_name, 'days' => '7' }])
  end

  it 'shows the confidential name for a project that does not exist' do
    expect(rows.rows([{ '0' => 3 }])).to eq([{ 'project' => confidential_name, 'days' => '3' }])
  end

  it 'shows the confidential name for an accessible confidential project' do
    expect(rows.rows([{ confidential_project.id.to_s => 7 }])).to eq([{ 'project' => confidential_name, 'days' => '7' }])
  end

  context 'when the viewer may see confidential project names' do
    let(:role_permissions) { super().merge(can_view_confidential_project_names: true) }

    it 'shows the real name of an accessible confidential project' do
      expect(rows.rows([{ confidential_project.id.to_s => 7 }])).to eq([{ 'project' => 'Hidden Shelter', 'days' => '7' }])
    end
  end

  it 'names an accessible project for a legacy (non-ACL) viewer and hides an inaccessible one' do
    legacy_user = create(:user)
    legacy_user.legacy_roles << create(:role, **role_permissions)
    legacy_user.add_viewable(open_project)
    details = [{ open_project.id.to_s => 1 }, { inaccessible_project.id.to_s => 2 }]

    expect(described_class.new(user: legacy_user).rows(details).pluck('project')).to eq(['Open Shelter', confidential_name])
  end
end
