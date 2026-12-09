###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../models/hmis_data_quality_tool/shared_context'

RSpec.describe 'HmisDataQualityTool::WarehouseReports::ReportsController#items overlap details', type: :request do
  include_context 'DQ Tool test setup'

  let!(:report_definition) { create(:touch_point_report, url: 'hmis_data_quality_tool/warehouse_reports/reports', name: 'HMIS Data Quality Tool') }
  let!(:psh_project) { create_project(project_type: 3) }
  let!(:outside_psh_project) { create_project(project_type: 3) }
  let!(:client) { create_client_with_warehouse_link }
  let!(:second_source_client) do
    create(:hud_client, data_source: data_source, dob: client.DOB).tap do |source_client|
      create(:warehouse_client, destination_id: client.destination_client.id, source_id: source_client.id)
    end
  end
  let(:items_key) { 'Overlapping Moved-in PH' }

  before do
    HmisDataQualityTool::Goal.create!(coc_code: 'MA-500', global_overlap_checks: true)
    @inside_enrollment = create_enrollment(client: client, project: psh_project, entry_date: '2022-11-15'.to_date, exit_date: '2023-01-15'.to_date, move_in_date: '2022-12-01'.to_date)
    @outside_enrollment = create_enrollment(client: second_source_client, project: outside_psh_project, entry_date: '2022-11-20'.to_date, exit_date: '2023-02-01'.to_date, move_in_date: '2022-12-10'.to_date)
    @report = setup_report([psh_project.id])
    reports_collection = create(:collection)
    reports_collection.set_viewables({ reports: [report_definition.id], projects: [psh_project.id] })
    setup_access_control(user_with_client_access, report_role, reports_collection)
    sign_in user_with_client_access
  end

  after do
    HmisDataQualityTool::Goal.where(coc_code: 'MA-500').destroy_all
  end

  def items_page
    get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: items_key)
    expect(response).to have_http_status(:ok)
    Capybara.string(response.body)
  end

  describe 'HTML drilldown' do
    it 'renders the details as a table with labelled columns instead of JSON' do
      page = items_page

      expect(page).to have_css('td table th', text: 'HMIS Personal ID')
      expect(page).to have_css('td table th', text: 'Entry Date')
      expect(response.body).not_to include('"entry_date":')
    end

    it 'shows each overlapping enrollment its own Personal ID and the in-report project name' do
      detail_cells = items_page.all('td table td').map(&:text)

      expect(client.PersonalID).not_to eq(second_source_client.PersonalID)
      expect(detail_cells).to include(client.PersonalID, second_source_client.PersonalID, psh_project.ProjectName)
    end

    it 'shows the outside enrollment as an outside-report row' do
      rows = items_page.all('td table tr').map { |tr| tr.all('td').map(&:text) }
      outside_row = rows.detect { |cells| cells.include?(second_source_client.PersonalID) }

      expect(outside_row).to include('Yes', second_source_client.PersonalID)
    end
  end
end
