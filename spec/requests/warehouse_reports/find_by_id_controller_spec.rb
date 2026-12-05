###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'WarehouseReports::FindByIdController', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:hmis_ds_viewable_collection) { create(:collection) }
  let!(:role) do
    create(
      :role,
      can_view_all_reports: true,
      can_view_assigned_reports: true,
      can_view_clients: true,
      can_view_client_name: true,
      can_view_full_ssn: true,
      can_view_full_dob: true,
    )
  end
  let!(:report) { create(:touch_point_report, url: 'warehouse_reports/find_by_id', name: 'Bulk Find Client Details by ID') }

  let!(:hmis_ds) { create(:hmis_primary_data_source) }
  let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
  let!(:organization) { create(:hud_organization, data_source: hmis_ds) }
  let!(:project) { create(:grda_warehouse_hud_project, organization: organization, data_source: hmis_ds) }

  let!(:restricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Restricted', last_name: 'Client') }
  let!(:restricted_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Restricted', LastName: 'Client', SSN: '111223333', DOB: Date.new(1990, 1, 1)) }
  let!(:open_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Open', last_name: 'Client') }
  let!(:open_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Open', LastName: 'Client', SSN: '999887777', DOB: Date.new(1985, 6, 15), VeteranStatus: 1) }
  let!(:restricted_enrollment) { create(:hud_enrollment, client: GrdaWarehouse::Hud::Client.find(restricted_source_client.id), data_source: hmis_ds, project: project) }
  let!(:open_enrollment) { create(:hud_enrollment, client: GrdaWarehouse::Hud::Client.find(open_source_client.id), data_source: hmis_ds, project: project) }

  let!(:hidden_ds) { create(:source_data_source) }
  let!(:hidden_source_client) { create(:grda_warehouse_hud_client, data_source: hidden_ds, FirstName: 'Hidden', LastName: 'Person') }
  let!(:hidden_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Hidden', LastName: 'Person', SSN: '555443333', DOB: Date.new(1970, 2, 2)) }

  after { GrdaWarehouse::Config.invalidate_cache }

  before do
    # Visibility lookups are Rails.cache-backed and outlive each example's transaction.
    Rails.cache.clear
    Collection.maintain_system_groups
    collection.set_viewables({ reports: [report.id], projects: [project.id] })
    hmis_ds_viewable_collection.add_viewable(hmis_ds)
    setup_access_control(user, role, collection)
    setup_access_control(user, role, hmis_ds_viewable_collection)
    [
      [restricted_destination_client, restricted_source_client, hmis_ds],
      [open_destination_client, open_source_client, hmis_ds],
      [hidden_destination_client, hidden_source_client, hidden_ds],
    ].each do |destination, source, data_source|
      GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, data_source_id: data_source.id, id_in_source: source.id.to_s)
    end
    restricted_source_client.mark_as_restricted!(user: hmis_user)
    sign_in user
  end

  def search(ids, format: :html)
    post search_warehouse_reports_find_by_id_index_path(format: format), params: { client: { id: ids.join(', ') } }
  end

  def html_rows
    Nokogiri::HTML(response.body).css('table tbody tr').map { |tr| tr.css('td').map { |td| td.text.strip } }
  end

  def rendered_workbook
    excel_file = Tempfile.new(['find_by_id', '.xlsx'])
    excel_file.binmode
    excel_file.write(response.body)
    excel_file.close
    Roo::Excelx.new(excel_file.path)
  ensure
    excel_file&.unlink
  end

  def xlsx_data_rows
    sheet = rendered_workbook.sheet(0)
    return [] if sheet.last_row.nil? || sheet.last_row <= sheet.first_row

    ((sheet.first_row + 1)..sheet.last_row).map { |i| sheet.row(i) }
  end

  it 'redacts the name, SSN, and DOB of a restricted client in the html table' do
    search([restricted_destination_client.id])

    expect(html_rows.map(&:first)).to eq([restricted_destination_client.id.to_s])
    expect(html_rows.first[1..2]).to eq(['Name Redacted', 'Name Redacted'])
    expect(response.body).not_to include('111223333')
    expect(response.body).not_to include('111-22-3333')
    expect(html_rows.first[3]).to eq('Redacted')
    expect(html_rows.first[4]).to eq('Redacted')
  end

  it 'shows an unrestricted client name, SSN, and DOB in the html table' do
    search([open_destination_client.id])

    expect(html_rows).to eq([[open_destination_client.id.to_s, 'Client', 'Open', '999-88-7777', 'Jun 15, 1985', 'Yes']])
  end

  it 'redacts the name, SSN, and DOB of a restricted client in the Excel export' do
    GrdaWarehouse::Config.first_or_create.update!(include_pii_in_detail_downloads: true)
    GrdaWarehouse::Config.invalidate_cache

    search([restricted_destination_client.id], format: :xlsx)

    expect(response).to have_http_status(:success)
    row = xlsx_data_rows.find { |r| r[0] == restricted_destination_client.id }
    expect(row[1]).to eq('Name Redacted')
    expect(row[2]).to eq('Name Redacted')
    expect(row[3]).to eq('Redacted')
    expect(row[4]).to eq('Redacted')
  end

  it 'shows an unrestricted client name, SSN, and DOB in the Excel export' do
    GrdaWarehouse::Config.first_or_create.update!(include_pii_in_detail_downloads: true)
    GrdaWarehouse::Config.invalidate_cache

    search([open_destination_client.id], format: :xlsx)

    expect(response).to have_http_status(:success)
    row = xlsx_data_rows.find { |r| r[0] == open_destination_client.id }
    expect(row[1]).to eq('Open')
    expect(row[2]).to eq('Client')
    expect(row[3].to_s).to eq('999-88-7777')
    expect(row[4].to_s).to eq('Jun 15, 1985')
    expect(row[5]).to eq(1)
  end

  it 'redacts name, SSN, and DOB in the Excel export when detail downloads exclude PII' do
    GrdaWarehouse::Config.first_or_create.update!(include_pii_in_detail_downloads: false)
    GrdaWarehouse::Config.invalidate_cache

    search([open_destination_client.id], format: :xlsx)

    row = xlsx_data_rows.find { |r| r[0] == open_destination_client.id }
    expect(row[1]).to eq('Name Redacted')
    expect(row[2]).to eq('Name Redacted')
    expect(row[3]).to eq('Redacted')
    expect(row[4]).to eq('Redacted')
  end

  it 'omits a client outside the user\'s visibility from the html table' do
    search([open_destination_client.id, hidden_destination_client.id])

    expect(html_rows.map(&:first)).to eq([open_destination_client.id.to_s])
    expect(response.body).not_to include('>Hidden<')
    expect(response.body).not_to include('555-44-3333')
    expect(response.body).not_to include('XXX-XX-3333')
  end

  it 'omits a client outside the user\'s visibility from the Excel export' do
    search([open_destination_client.id, hidden_destination_client.id], format: :xlsx)

    expect(xlsx_data_rows.map(&:first)).to contain_exactly(open_destination_client.id)
  end

  context 'when the role lacks client name permission' do
    let!(:role) do
      create(:role, can_view_all_reports: true, can_view_assigned_reports: true, can_view_clients: true, can_view_client_name: false, can_view_full_ssn: true, can_view_full_dob: true)
    end

    it 'redacts the name of a visible client' do
      search([open_destination_client.id])

      expect(html_rows).to eq([[open_destination_client.id.to_s, 'Name Redacted', 'Name Redacted', '999-88-7777', 'Jun 15, 1985', 'Yes']])
    end

    it 'redacts the name of a visible client in the Excel export' do
      GrdaWarehouse::Config.first_or_create.update!(include_pii_in_detail_downloads: true)
      GrdaWarehouse::Config.invalidate_cache

      search([open_destination_client.id], format: :xlsx)

      row = xlsx_data_rows.find { |r| r[0] == open_destination_client.id }
      expect(row[1]).to eq('Name Redacted')
      expect(row[2]).to eq('Name Redacted')
      expect(row[3].to_s).to eq('999-88-7777')
      expect(row[4].to_s).to eq('Jun 15, 1985')
    end
  end

  context 'when the role lacks full SSN and DOB permissions' do
    let!(:role) do
      create(:role, can_view_all_reports: true, can_view_assigned_reports: true, can_view_clients: true, can_view_client_name: true, can_view_full_ssn: false, can_view_full_dob: false)
    end

    it 'masks the SSN and DOB of a visible client' do
      search([open_destination_client.id])

      expect(html_rows).to eq([[open_destination_client.id.to_s, 'Client', 'Open', 'XXX-XX-7777', 'Redacted', 'Yes']])
      expect(response.body).not_to include('999-88-7777')
    end

    it 'masks the SSN and DOB of a visible client in the Excel export' do
      GrdaWarehouse::Config.first_or_create.update!(include_pii_in_detail_downloads: true)
      GrdaWarehouse::Config.invalidate_cache

      search([open_destination_client.id], format: :xlsx)

      row = xlsx_data_rows.find { |r| r[0] == open_destination_client.id }
      expect(row[1]).to eq('Open')
      expect(row[2]).to eq('Client')
      expect(row[3].to_s).to eq('XXX-XX-7777')
      expect(row[4]).to eq('Redacted')
    end
  end

  context 'when the role cannot view reports' do
    let!(:role) do
      create(:role, can_view_all_reports: false, can_view_assigned_reports: false, can_view_clients: true, can_view_client_name: true, can_view_full_ssn: true, can_view_full_dob: true)
    end

    it 'refuses the search and returns no client data' do
      search([open_destination_client.id])

      expect(response).to have_http_status(:redirect)
      expect(response.body).not_to include('999-88-7777')
      expect(response.body).not_to include('Open')
    end
  end

  context 'with a stubbed id limit' do
    let!(:second_open_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Second', LastName: 'Client') }
    let!(:second_open_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Second', last_name: 'Client') }
    let!(:second_open_enrollment) { create(:hud_enrollment, client: GrdaWarehouse::Hud::Client.find(second_open_source_client.id), data_source: hmis_ds, project: project) }
    let(:visible_ids) { [open_destination_client.id, second_open_destination_client.id] }

    before do
      stub_const('WarehouseReports::FindByIdController::MAX_IDS', 2)
      GrdaWarehouse::WarehouseClient.create!(destination_id: second_open_destination_client.id, source_id: second_open_source_client.id, data_source_id: hmis_ds.id, id_in_source: second_open_source_client.id.to_s)
    end

    it 'returns no rows and shows the limit in the html view' do
      search(visible_ids + [restricted_destination_client.id])

      expect(html_rows).to be_empty
      expect(response.body).to include('Search at most 2 ids at a time.')
    end

    it 'shows the limit as an html page instead of an Excel file when the download exceeds it' do
      search(visible_ids + [restricted_destination_client.id], format: :xlsx)

      expect(response.media_type).to eq('text/html')
      expect(response.body).to include('Search at most 2 ids at a time.')
      expect(html_rows).to be_empty
    end

    it 'ignores leading separators when counting ids' do
      stub_const('WarehouseReports::FindByIdController::MAX_IDS', 1)

      search(['', open_destination_client.id])

      expect(html_rows.map(&:first)).to eq([open_destination_client.id.to_s])
    end

    it 'returns every row when the id count equals the limit' do
      search(visible_ids)

      expect(html_rows.map(&:first)).to match_array(visible_ids.map(&:to_s))
    end

    it 'counts an id with leading zeros as the same id' do
      stub_const('WarehouseReports::FindByIdController::MAX_IDS', 1)

      search([open_destination_client.id, "00#{open_destination_client.id}"])

      expect(html_rows.map(&:first)).to eq([open_destination_client.id.to_s])
    end

    it 'ignores ids longer than 18 digits and still finds the other ids' do
      stub_const('WarehouseReports::FindByIdController::MAX_IDS', 1)

      search(['9' * 30, open_destination_client.id])

      expect(response).to have_http_status(:success)
      expect(response.body).not_to include('Search at most 1 ids at a time.')
      expect(html_rows.map(&:first)).to eq([open_destination_client.id.to_s])
    end

    it 'finds a client by a zero-padded id longer than 18 digits' do
      search([open_destination_client.id.to_s.rjust(22, '0')])

      expect(html_rows.map(&:first)).to eq([open_destination_client.id.to_s])
    end

    it 'counts a plain id and its zero-padded form longer than 18 digits as one id' do
      stub_const('WarehouseReports::FindByIdController::MAX_IDS', 1)

      search([open_destination_client.id, open_destination_client.id.to_s.rjust(22, '0')])

      expect(html_rows.map(&:first)).to eq([open_destination_client.id.to_s])
      expect(response.body).not_to include('Search at most 1 ids at a time.')
    end

    it 'counts a repeated id once' do
      search(visible_ids + [open_destination_client.id, open_destination_client.id])

      expect(html_rows.map(&:first)).to match_array(visible_ids.map(&:to_s))
    end
  end
end
