###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'MaYyaReport::WarehouseReports::Reports#criteria', type: :request do
  let(:data_source) { create(:data_source_fixed_id) }
  let(:organization) { create(:hud_organization, data_source: data_source) }
  let(:other_organization) { create(:hud_organization, data_source: data_source) }
  let!(:org_projects) do
    create_list(:grda_warehouse_hud_project, 6, organization: organization, data_source: data_source)
  end
  let!(:other_org_project) do
    create(:grda_warehouse_hud_project, organization: other_organization, data_source: data_source)
  end
  let!(:confidential_project) do
    create(:grda_warehouse_hud_project, organization: organization, data_source: data_source, confidential: true)
  end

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

  def create_user(role_name, **permissions)
    role = create(:role, name: role_name, **permissions)
    user = create(:user)
    role.add(user)
    access_group = create(:access_group)
    access_group.add(user)
    access_group.add_viewable(report_definition)
    access_group.add_viewable(data_source)
    user
  end

  let(:runner) do
    create_user(
      'Runner',
      can_view_assigned_reports: true,
      can_view_projects: true,
      can_view_project_related_filters: true,
      can_report_on_confidential_projects: true,
      can_view_confidential_project_names: true,
    )
  end
  let(:report) do
    MaYyaReport::Report.create!(user_id: runner.id, options: { organization_ids: [organization.id] })
  end

  context 'when the report belongs to the signed-in user' do
    let(:viewer) { runner }

    before do
      sign_in(viewer)
      get criteria_ma_yya_report_warehouse_reports_report_path(report)
    end

    it 'lists every project the report ran for without truncating, and no others' do
      expect(response).to have_http_status(:ok)
      expect(org_projects.map { |project| response.body.include?(project.ProjectName) }).to all(be(true))
      expect(response.body).to include(confidential_project.ProjectName)
      expect(response.body).not_to include(other_org_project.ProjectName)
      expect(response.body).not_to match(/\d+ more/)
    end
  end

  context 'when another user views a report they did not run' do
    before do
      sign_in(viewer)
      get criteria_ma_yya_report_warehouse_reports_report_path(report)
    end

    context 'with only can_view_assigned_reports' do
      let(:viewer) { create_user('Assigned Viewer', can_view_assigned_reports: true) }

      it 'responds not found' do
        expect(response).to have_http_status(:not_found)
      end
    end

    context 'with can_view_all_reports and no confidential name permission' do
      let(:viewer) { create_user('All Reports Viewer', can_view_all_reports: true) }

      it 'masks the confidential project name and shows the others' do
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(GrdaWarehouse::Hud::Project.confidential_project_name)
        expect(response.body).not_to include(confidential_project.ProjectName)
        expect(response.body).to include(org_projects.first.ProjectName)
      end
    end
  end

  context 'when the report was run by a user who has since been deleted' do
    let(:viewer) { create_user('All Reports Viewer', can_view_all_reports: true) }

    before do
      report
      runner.destroy
      sign_in(viewer)
      get criteria_ma_yya_report_warehouse_reports_report_path(report)
    end

    it 'shows an unavailable note for the projects and none of the project names' do
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Unavailable (the user who ran this report has been deleted)')
      expect(response.body).not_to include(org_projects.first.ProjectName)
    end
  end

  context 'when exporting the report to xlsx as a user who cannot see confidential names' do
    let(:viewer) { create_user('All Reports Viewer', can_view_all_reports: true) }

    it 'masks the confidential project name in the Report Details sheet' do
      sign_in(viewer)
      get ma_yya_report_warehouse_reports_report_path(report, format: :xlsx)

      file = Tempfile.new(['ma_yya', '.xlsx'])
      begin
        file.binmode
        file.write(response.body)
        file.close
        rows = Roo::Excelx.new(file.path).sheet('Report Details').to_a.flatten.map(&:to_s)
      ensure
        file.unlink
      end

      expect(response.media_type).to eq('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      expect(rows.join("\n")).to include(GrdaWarehouse::Hud::Project.confidential_project_name)
      expect(rows.join("\n")).to include(org_projects.first.ProjectName)
      expect(rows.join("\n")).not_to include(confidential_project.ProjectName)
    end
  end
end
