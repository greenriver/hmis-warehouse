###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'shared_contexts/hud_enrollment_builders'

RSpec.describe 'HmisDataQualityTool::WarehouseReports::ReportsController#items project names', type: :request do
  include_context 'HUD enrollment builders'

  let!(:viewer) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:role, can_view_all_reports: true, can_view_assigned_reports: true, can_view_clients: true, can_view_projects: true) }
  let!(:report_definition) { create(:touch_point_report, url: 'hmis_data_quality_tool/warehouse_reports/reports', name: 'HMIS Data Quality Tool') }
  let!(:project) { create_project(project_type: 1) }
  let!(:report) { HmisDataQualityTool::Report.create!(user_id: create(:acl_user).id, report_name: 'HMIS Data Quality Tool', options: {}, question_names: []) }

  before do
    project.update!(ProjectName: 'Hidden Shelter', confidential: true)
    Collection.maintain_system_groups
    collection.set_viewables({ reports: [report_definition.id], projects: [project.id] })
    setup_access_control(viewer, role, collection)
    source = create_client_with_warehouse_link
    enrollment = create_enrollment(client: source, project: project, entry_date: 2.months.ago.to_date)
    HmisDataQualityTool::Enrollment.create!(
      report_id: report.id,
      client_id: source.id,
      destination_client_id: source.destination_client.id,
      enrollment_id: enrollment.id,
      data_source_id: source.data_source_id,
      project_id: project.id,
      project_name: 'Hidden Shelter',
      ch_at_entry: true,
    )
    sign_in viewer
  end

  it 'masks a confidential project name stored by another user on the drilldown page' do
    get items_hmis_data_quality_tool_warehouse_reports_report_path(report, key: 'enrollment_any_ch')

    expect(response).to have_http_status(:ok)
    expect(Capybara.string(response.body).all('td').map { |td| td.text.strip }).to include('Confidential Project')
    expect(response.body).not_to include('Hidden Shelter')
  end

  it 'masks a confidential project name stored by another user in the Excel download' do
    get items_hmis_data_quality_tool_warehouse_reports_report_path(report, key: 'enrollment_any_ch', format: :xlsx)

    sheet = Roo::Excelx.new(StringIO.new(response.body), extension: :xlsx).sheet(0)
    record = sheet.row(1).zip(sheet.row(2)).to_h
    expect(record['Project Name']).to eq('Confidential Project')
  end
end
