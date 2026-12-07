###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'MaYyaReport::WarehouseReports::Reports#create', type: :request do
  let(:report_definition) do
    # Must match this controller's index route; WarehouseReportAuthorization#related_report
    # looks up a ReportDefinition by it to authorize the request.
    GrdaWarehouse::WarehouseReports::ReportDefinition.create!(
      url: 'ma_yya_report/warehouse_reports/reports',
      name: 'MA YYA Report',
      report_group: 'Reports',
      description: 'MA YYA Report',
    )
  end
  let(:role) { create(:role, can_view_assigned_reports: true, can_view_project_related_filters: true) }
  let(:access_group) { create(:access_group) }
  let(:user) do
    user = create(:user)
    role.add(user)
    access_group.add(user)
    access_group.add_viewable(report_definition)
    user
  end
  let!(:viewable_group) { create(:project_group) }
  let!(:hidden_group) { create(:project_group) }
  let(:filter_params) do
    {
      start: '2024-01-01',
      end: '2024-03-31',
      age_ranges: ['under_eighteen'],
      project_group_ids: [viewable_group.id, hidden_group.id],
    }
  end

  before do
    access_group.add_viewable(viewable_group)
    sign_in(user)
  end

  it 'stores only the project groups the user can view' do
    expect do
      post ma_yya_report_warehouse_reports_reports_path, params: { filter: filter_params }
    end.to change(MaYyaReport::Report, :count).by(1)

    expect(MaYyaReport::Report.last.options['project_group_ids'].map(&:to_i)).to contain_exactly(viewable_group.id)
  end

  it 'stores no project groups when the selection is blank' do
    post ma_yya_report_warehouse_reports_reports_path, params: { filter: filter_params.merge(project_group_ids: ['']) }

    expect(MaYyaReport::Report.last.options['project_group_ids']).to eq([])
  end
end
