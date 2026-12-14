###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'MaYyaReport::WarehouseReports::Reports#show', type: :request do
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
  let(:role) { create(:role, can_view_all_reports: true) }
  let(:user) do
    user = create(:user)
    role.add(user)
    access_group = create(:access_group)
    access_group.add(user)
    access_group.add_viewable(report_definition)
    user
  end
  let(:report) { MaYyaReport::Report.create!(user_id: user.id) }

  before { sign_in(user) }

  it 'links to the run-criteria modal' do
    get ma_yya_report_warehouse_reports_report_path(report)

    path = criteria_ma_yya_report_warehouse_reports_report_path(report)
    expect(Nokogiri::HTML(response.body).css("a[href='#{path}'][data-loads-in-ajax-modal]").size).to eq(1)
  end

  context 'when the report ran for projects the user cannot see by name' do
    let(:data_source) { create(:data_source_fixed_id) }
    let(:organization) { create(:hud_organization, data_source: data_source) }
    let!(:visible_project) do
      create(:grda_warehouse_hud_project, organization: organization, data_source: data_source)
    end
    let!(:confidential_project) do
      create(:grda_warehouse_hud_project, organization: organization, data_source: data_source, confidential: true)
    end
    let(:runner) do
      role = create(
        :role,
        name: 'Runner',
        can_view_assigned_reports: true,
        can_view_projects: true,
        can_view_project_related_filters: true,
        can_report_on_confidential_projects: true,
        can_view_confidential_project_names: true,
      )
      runner = create(:user)
      role.add(runner)
      group = create(:access_group)
      group.add(runner)
      group.add_viewable(data_source)
      runner
    end
    let!(:report) do
      MaYyaReport::Report.create!(user_id: runner.id, options: { organization_ids: [organization.id] })
    end

    it 'shows the confidential placeholder and not the confidential project name' do
      get ma_yya_report_warehouse_reports_report_path(report)

      expect(response.body).to include(GrdaWarehouse::Hud::Project.confidential_project_name)
      expect(response.body).to include(visible_project.ProjectName)
      expect(response.body).not_to include(confidential_project.ProjectName)
    end
  end
end
