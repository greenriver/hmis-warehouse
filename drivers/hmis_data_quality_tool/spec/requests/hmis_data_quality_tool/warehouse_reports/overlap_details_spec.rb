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

  def limited_user
    create(:acl_user).tap do |limited|
      limited_role = create(:role, name: 'DQ Tool Test Role - One Project', can_view_all_reports: true, can_view_assigned_reports: true, can_view_projects: true, can_view_clients: true, can_view_project_related_filters: true)
      limited_collection = create(:collection)
      limited_collection.set_viewables({ reports: [report_definition.id], projects: [psh_project.id] })
      setup_access_control(limited, limited_role, limited_collection)
    end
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

    it 'redacts the outside enrollment project name and identifiers for a user limited to the report project' do
      sign_in limited_user
      page = items_page
      outside_row = page.all('td table tr').map { |tr| tr.all('td').map(&:text) }.detect { |cells| cells.include?('Yes') }

      expect(outside_row).to include('(Redacted)', '(Project Name Redacted)')
      expect(page.all('td').map(&:text)).not_to include(second_source_client.PersonalID.to_s, @outside_enrollment.EnrollmentID.to_s, outside_psh_project.ProjectName)
    end
  end

  describe 'Excel download' do
    let(:detail_sheet_name) { 'Overlapping Moved-in PH details' }

    def workbook
      get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: items_key, format: :xlsx)
      expect(response).to have_http_status(:ok)
      Roo::Excelx.new(StringIO.new(response.body), extension: :xlsx)
    end

    def rows_of(book, name)
      sheet = book.sheet(name)
      (1..sheet.last_row).map { |row| sheet.row(row) }
    end

    it 'adds one worksheet per structured column after the main sheet' do
      result = @report.result_from_key(items_key)

      expect(workbook.sheets).to eq(["#{result.category} #{result.title}".slice(0, 31), detail_sheet_name])
    end

    it 'drops the structured column from the main sheet but keeps the count column' do
      main_header = workbook.sheet(0).row(1)

      expect(main_header).to include('Warehouse Client ID', 'Overlapping Moved-in PH')
      expect(main_header).not_to include(detail_sheet_name)
    end

    it 'writes labelled columns that no row lacks, led by the main-sheet row reference' do
      header = rows_of(workbook, detail_sheet_name).first

      expect(header).to eq(
        [
          'Warehouse Client ID', 'Overlap', 'HMIS Personal ID', 'HMIS Enrollment ID', 'Data Source', 'Project',
          'Entry Date', 'Move-in Date', 'Exit Date', 'Outside Report', 'Warehouse Enrollment ID'
        ],
      )
    end

    it 'writes one row per overlapping enrollment, each with its own Personal ID' do
      book = workbook
      rows = rows_of(book, detail_sheet_name).drop(1)
      by_personal_id = rows.index_by { |row| row[2].to_s }

      expect(rows.size).to eq(2)
      expect(rows.map { |row| row[0].to_s }).to all(eq(client.destination_client.id.to_s))
      expect(rows.map { |row| row[1] }).to all(eq(1))
      expect(by_personal_id.keys).to contain_exactly(client.PersonalID.to_s, second_source_client.PersonalID.to_s)
      expect(by_personal_id[second_source_client.PersonalID.to_s][9]).to eq('Yes')
      expect(by_personal_id[client.PersonalID.to_s][5]).to eq(psh_project.ProjectName)
    end

    it 'writes date columns as dates' do
      book = workbook
      book.default_sheet = detail_sheet_name
      entry_dates = [2, 3].map { |row| [book.celltype(row, 7), book.cell(row, 7)] }

      expect(entry_dates).to contain_exactly([:date, '2022-11-15'.to_date], [:date, '2022-11-20'.to_date])
    end

    it 'writes identifier columns as text so leading zeros survive' do
      @outside_enrollment.update!(PersonalID: '00123')

      book = workbook
      book.default_sheet = detail_sheet_name
      personal_ids = [2, 3].map { |row| book.cell(row, 3) }

      expect(personal_ids).to include('00123')
      expect([2, 3].map { |row| book.celltype(row, 3) }).to all(eq(:string))
    end

    it 'redacts the outside enrollment on every worksheet for a user limited to the report project' do
      sign_in limited_user

      book = workbook
      cells = book.sheets.flat_map { |name| rows_of(book, name).flatten.compact.map(&:to_s) }
      outside_row = rows_of(book, detail_sheet_name).detect { |row| row.include?('Yes') }

      expect(cells).not_to include(second_source_client.PersonalID.to_s, @outside_enrollment.EnrollmentID.to_s, outside_psh_project.ProjectName)
      expect(outside_row).to include('(Redacted)', '(Project Name Redacted)')
      expect(outside_row.values_at(2, 3, 4)).to eq(['(Redacted)'] * 3)
    end

    context 'with a flagged client whose details are empty' do
      let!(:empty_client) { create_client_with_warehouse_link }

      before do
        create_enrollment(client: empty_client, project: psh_project, entry_date: '2022-11-15'.to_date, exit_date: '2023-01-15'.to_date, move_in_date: '2022-12-01'.to_date)
        create_enrollment(client: empty_client, project: outside_psh_project, entry_date: '2022-11-20'.to_date, exit_date: '2023-02-01'.to_date, move_in_date: '2022-12-10'.to_date)
        @report = setup_report([psh_project.id])
        HmisDataQualityTool::Client.where(report_id: @report.id, client_id: empty_client.id).update_all(overlapping_post_move_in_details: [])
      end

      it 'adds no detail rows for it' do
        book = workbook
        main_ids = book.sheet(0).column(1).drop(1).map(&:to_s)
        detail_ids = rows_of(book, detail_sheet_name).drop(1).map { |row| row[0].to_s }

        expect(main_ids).to include(empty_client.destination_client.id.to_s, client.destination_client.id.to_s)
        expect(detail_ids).to eq([client.destination_client.id.to_s] * 2)
      end
    end
  end
end
