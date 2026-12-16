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
  let!(:outside_data_source) { create(:source_data_source, name: 'Outside Source Name', short_name: 'OSN') }
  let!(:outside_organization) { create(:hud_organization, data_source: outside_data_source) }
  let!(:outside_psh_project) do
    create(:hud_project, project_type: 3, organization: outside_organization, data_source: outside_data_source, ContinuumProject: 1).tap do |project|
      create(:hud_project_coc, project: project, ProjectID: project.ProjectID, data_source: outside_data_source, coc_code: 'MA-500')
    end
  end
  let!(:client) { create_client_with_warehouse_link }
  let!(:second_source_client) do
    create(:hud_client, data_source: outside_data_source, dob: client.DOB, PersonalID: 'OUTSIDE-PID').tap do |source_client|
      create(:warehouse_client, destination_id: client.destination_client.id, source_id: source_client.id)
    end
  end
  let(:items_key) { 'Overlapping Moved-in PH' }

  before do
    HmisDataQualityTool::Goal.create!(coc_code: 'MA-500', global_overlap_checks: true)
    @inside_enrollment = create_enrollment(client: client, project: psh_project, entry_date: '2022-11-15'.to_date, exit_date: '2023-01-15'.to_date, move_in_date: '2022-12-01'.to_date)
    @outside_enrollment = create_outside_enrollment(client: second_source_client, project: outside_psh_project, entry_date: '2022-11-20'.to_date, exit_date: '2023-02-01'.to_date, move_in_date: '2022-12-10'.to_date)
    @report = setup_report([psh_project.id])
    reports_collection = create(:collection)
    reports_collection.set_viewables({ reports: [report_definition.id], projects: [psh_project.id] })
    setup_access_control(user_with_client_access, report_role, reports_collection)
    sign_in user_with_client_access
  end

  after do
    HmisDataQualityTool::Goal.where(coc_code: 'MA-500').destroy_all
  end

  # create_enrollment builds in the main data source; move the enrollment and its exit to the outside one
  def create_outside_enrollment(enrollment_id: 'OUTSIDE-EID', **args)
    enrollment = create_enrollment(**args)
    GrdaWarehouse::Hud::Exit.where(data_source_id: data_source.id, EnrollmentID: enrollment.EnrollmentID).update_all(data_source_id: outside_data_source.id, EnrollmentID: enrollment_id)
    enrollment.update!(data_source_id: outside_data_source.id, EnrollmentID: enrollment_id)
    enrollment
  end

  # The pair cell spans its rows, so rows after the first in a pair start one cell short.
  def detail_rows(page)
    page.all('td table').flat_map do |table|
      headers = table.all('th').map(&:text)
      pair = nil
      table.all('tr').filter_map do |tr|
        cells = tr.all('td').map(&:text)
        next if cells.empty?

        if cells.size == headers.size
          pair = cells.first
        else
          cells.unshift(pair)
        end
        headers.zip(cells).to_h
      end
    end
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
      expect(page).to have_css('td table td[rowspan="2"]', text: '1', count: 1)
      expect(page).not_to have_css('td pre')
      expect(page).not_to have_css('td table a')
    end

    it 'shows each overlapping enrollment its own Personal ID and the in-report project name' do
      detail_cells = items_page.all('td table td').map(&:text)

      expect(client.PersonalID).not_to eq(second_source_client.PersonalID)
      expect(detail_cells).to include(client.PersonalID, second_source_client.PersonalID, psh_project.ProjectName)
    end

    it 'marks whether each enrollment\'s project is included in the report' do
      included = detail_rows(items_page).to_h { |row| row.values_at('HMIS Personal ID', 'Project Included in Report?') }

      expect(included).to eq(client.PersonalID => 'Yes', second_source_client.PersonalID => 'No')
    end

    it 'explains rows for projects not included in the report' do
      expect(items_page).to have_text('Overlaps can involve projects that weren\'t selected for this report.')
    end

    it 'omits the explanation when every listed project is included in the report' do
      @report = setup_report([psh_project.id, outside_psh_project.id])
      page = items_page

      expect(detail_rows(page).map { |row| row['Project Included in Report?'] }).to eq(['Yes', 'Yes'])
      expect(page).not_to have_text('weren\'t selected for this report')
    end

    it 'redacts the outside enrollment project name and identifiers for a user limited to the report project' do
      sign_in limited_user
      page = items_page
      outside_row = detail_rows(page).detect { |row| row['Project Included in Report?'] == 'No' }

      expect(outside_row).to include('Project' => '(Project Name Redacted)')
      expect(outside_row.values_at('HMIS Personal ID', 'HMIS Enrollment ID', 'Data Source')).to eq(['(Redacted)'] * 3)
      expect(page.all('td').map(&:text)).not_to include('OUTSIDE-PID', 'OUTSIDE-EID', outside_data_source.name, outside_psh_project.ProjectName)
    end
  end

  describe 'a key that matches no section' do
    it 'renders the empty state instead of raising' do
      get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: 'Not A Section')

      expect(response).to have_http_status(:ok)
    end

    it 'returns not found for the Excel download' do
      get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: 'Not A Section', format: :xlsx)

      expect(response).to have_http_status(:not_found)
    end

    it 'does not create a report cell for the unknown key' do
      expect do
        get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: 'Not A Section')
      end.not_to(change { @report.report_cells.count })
    end
  end

  describe 'non-overlap drilldowns' do
    it 'does not build the overlap details lookup' do
      expect_any_instance_of(HmisDataQualityTool::Report).not_to receive(:overlap_details_lookup)

      get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: 'Race')

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'Excel download' do
    let(:detail_sheet_name) { 'Overlap Moved-in PH Details' }

    def workbook
      get items_hmis_data_quality_tool_warehouse_reports_report_path(@report, key: items_key, format: :xlsx)
      expect(response).to have_http_status(:ok)
      Roo::Excelx.new(StringIO.new(response.body), extension: :xlsx)
    end

    def rows_of(book, name)
      sheet = book.sheet(name)
      (1..sheet.last_row).map { |row| sheet.row(row) }
    end

    def detail_records(book)
      header, *rows = rows_of(book, detail_sheet_name)
      rows.map { |row| header.zip(row).to_h }
    end

    def detail_column(book, title)
      (1..book.last_column(detail_sheet_name)).detect { |column| book.cell(1, column, detail_sheet_name) == title }
    end

    it 'adds one worksheet per structured column after the main sheet' do
      result = @report.result_from_key(items_key)

      expect(workbook.sheets).to eq(["#{result.category} #{result.title}".slice(0, 31), detail_sheet_name])
    end

    it 'drops the structured column from the main sheet but keeps the count column' do
      main_header = workbook.sheet(0).row(1)

      expect(main_header).to include('Warehouse Client ID', 'Overlapping Moved-in PH')
      expect(main_header).not_to include('Overlapping Moved-in PH details')
    end

    it 'writes labelled columns that no row lacks, led by the main-sheet row reference' do
      header = rows_of(workbook, detail_sheet_name).first

      expect(header).to eq(
        [
          'Warehouse Client ID', 'Overlap Pair', 'Entry Date', 'Move-in Date', 'Exit Date', 'HMIS Personal ID',
          'HMIS Enrollment ID', 'Data Source', 'Project', 'Project Included in Report?', 'Warehouse Enrollment ID'
        ],
      )
    end

    it 'writes one row per overlapping enrollment, each with its own Personal ID' do
      records = detail_records(workbook)
      by_personal_id = records.index_by { |record| record['HMIS Personal ID'].to_s }

      expect(records.size).to eq(2)
      expect(records.map { |record| record['Warehouse Client ID'].to_s }).to all(eq(client.destination_client.id.to_s))
      expect(records.map { |record| record['Overlap Pair'] }).to all(eq(1))
      expect(by_personal_id.keys).to contain_exactly(client.PersonalID.to_s, second_source_client.PersonalID.to_s)
      expect(by_personal_id[second_source_client.PersonalID.to_s]['Project Included in Report?']).to eq('No')
      expect(by_personal_id[client.PersonalID.to_s]['Project']).to eq(psh_project.ProjectName)
    end

    it 'writes the client ID reference cell with the same numeric type as the main sheet' do
      book = workbook
      main_type = book.celltype(2, 1, book.sheets.first)
      detail_types = [2, 3].map { |row| book.celltype(row, 1, detail_sheet_name) }

      expect(book.cell(2, 1, book.sheets.first)).to eq(client.destination_client.id)
      expect(main_type).to eq(:float)
      expect(detail_types).to all(eq(main_type))
    end

    it 'writes date columns as dates' do
      book = workbook
      book.default_sheet = detail_sheet_name
      entry_column = detail_column(book, 'Entry Date')
      entry_dates = [2, 3].map { |row| [book.celltype(row, entry_column), book.cell(row, entry_column)] }
      other_types = ['Move-in Date', 'Exit Date'].index_with do |title|
        column = detail_column(book, title)
        (2..book.last_row).reject { |row| book.cell(row, column).nil? }.map { |row| book.celltype(row, column) }
      end

      expect(entry_dates).to contain_exactly([:date, '2022-11-15'.to_date], [:date, '2022-11-20'.to_date])
      expect(other_types.values).to all(be_present.and(all(eq(:date))))
    end

    it 'writes identifier columns as text so leading zeros survive' do
      @outside_enrollment.update!(PersonalID: '00123')

      book = workbook
      book.default_sheet = detail_sheet_name
      titles = ['HMIS Personal ID', 'HMIS Enrollment ID', 'Warehouse Enrollment ID']
      header = (1..book.last_column).map { |column| book.cell(1, column) }

      expect(header).to include(*titles)
      columns = titles.map { |title| header.index(title).succ }
      personal_ids = [2, 3].map { |row| book.cell(row, columns.first) }

      expect(personal_ids).to include('00123')
      columns.each do |column|
        expect([2, 3].map { |row| book.celltype(row, column) }).to all(eq(:string))
      end
    end

    it 'redacts the outside enrollment on every worksheet for a user limited to the report project' do
      sign_in limited_user

      book = workbook
      cells = book.sheets.flat_map { |name| rows_of(book, name).flatten.compact.map(&:to_s) }
      outside_record = detail_records(book).detect { |record| record['Project Included in Report?'] == 'No' }

      expect(cells).not_to include('OUTSIDE-PID', 'OUTSIDE-EID', outside_data_source.name, outside_psh_project.ProjectName)
      expect(outside_record).to include('Project' => '(Project Name Redacted)')
      expect(outside_record.values_at('HMIS Personal ID', 'HMIS Enrollment ID', 'Data Source')).to eq(['(Redacted)'] * 3)
    end

    context 'with a flagged client whose details are empty' do
      let!(:empty_client) { create_client_with_warehouse_link }

      before do
        create_enrollment(client: empty_client, project: psh_project, entry_date: '2022-11-15'.to_date, exit_date: '2023-01-15'.to_date, move_in_date: '2022-12-01'.to_date)
        create_enrollment(client: empty_client, project: create_project(project_type: 3), entry_date: '2022-11-20'.to_date, exit_date: '2023-02-01'.to_date, move_in_date: '2022-12-10'.to_date)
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
