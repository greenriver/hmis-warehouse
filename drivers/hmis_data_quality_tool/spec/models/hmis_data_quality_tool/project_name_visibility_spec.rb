###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisDataQualityTool::Report, '#project_names_for', type: :model do
  let(:viewer) { create(:acl_user) }
  let(:role_permissions) { { can_view_projects: true, can_view_assigned_reports: true } }
  let(:collection) { create(:collection) }
  let!(:project) { create(:hud_project, ProjectName: 'Hidden Shelter', confidential: true) }
  let(:report) { described_class.new }
  let(:confidential_name) { GrdaWarehouse::Hud::Project.confidential_project_name }
  let(:pii_policy) { viewer.reporting_policy_for_project(project_id: project.id) }

  before do
    Collection.maintain_system_groups
    collection.set_viewables({ projects: [project.id] })
    setup_access_control(viewer, create(:role, **role_permissions), collection)
  end

  def displayed_name(item)
    names = report.project_names_for(items: [item], user: viewer)
    item.download_value(:project_name, pii_policy: pii_policy, project_names: names)
  end

  [HmisDataQualityTool::Enrollment, HmisDataQualityTool::CurrentLivingSituation, HmisDataQualityTool::Inventory].each do |item_class|
    describe item_class.name do
      let(:item) { item_class.new(project_id: project.id, project_name: 'Hidden Shelter') }

      it 'shows the confidential name in place of a stored real name' do
        expect(displayed_name(item)).to eq(confidential_name)
      end

      context 'when the viewer may see confidential project names' do
        let(:role_permissions) { super().merge(can_view_confidential_project_names: true) }

        it 'shows the real name in place of a stored confidential name' do
          item.project_name = confidential_name

          expect(displayed_name(item)).to eq('Hidden Shelter')
        end
      end
    end
  end

  it 'shows the name of a non-confidential project deleted after the report ran' do
    project.update!(ProjectName: 'Closed Shelter', confidential: false)
    item = HmisDataQualityTool::Enrollment.new(project_id: project.id, project_name: 'Closed Shelter')
    project.destroy

    expect(displayed_name(item)).to eq('Closed Shelter')
  end

  it 'redacts the stored name when the item has no project id' do
    expect(displayed_name(HmisDataQualityTool::Enrollment.new(project_name: 'Hidden Shelter'))).to eq('(Project Name Redacted)')
  end

  it 'redacts the stored name when no names are supplied' do
    item = HmisDataQualityTool::Enrollment.new(project_id: project.id, project_name: 'Hidden Shelter')

    expect(item.download_value(:project_name, pii_policy: pii_policy)).to eq('(Project Name Redacted)')
  end
end
