###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'shared_contexts/hud_enrollment_builders'

RSpec.describe 'BuiltForZeroReport::WarehouseReports::Bfz client access', type: :request do
  include_context 'HUD enrollment builders'

  let(:report_only_role) { create(:role, can_view_all_reports: true) }
  let(:client_access_role) { create(:role, can_view_all_reports: true, can_view_clients: true, can_view_client_name: true) }
  let(:user) { create(:acl_user) }

  let!(:visible_project) { create_project(project_type: 1) }
  let!(:hidden_project) { create_project(project_type: 1) }
  let!(:visible_source_client) { create_client_with_warehouse_link(first_name: 'Visible', last_name: 'Alice') }
  let!(:hidden_source_client) { create_client_with_warehouse_link(first_name: 'Hidden', last_name: 'Bob') }
  let(:visible_destination_client) { visible_source_client.destination_client }
  let(:hidden_destination_client) { hidden_source_client.destination_client }

  let(:details_params) { { report: { section: 'adults', key: 'actively_homeless' } } }

  def cohort_row(client)
    { client_id: client.id, first_name: client.first_name, last_name: client.last_name, change: 'create', reason: 'Newly identified', changed_at: Date.current }
  end

  def name_cells_for(client)
    cells = Nokogiri::HTML(response.body).css('td').map { |td| td.text.strip }
    index = cells.index(client.id.to_s)
    raise "no row for client #{client.id}" unless index

    cells[index + 1, 2]
  end

  before do
    GrdaWarehouse::Config.where(id: 1).first_or_create.update!(enable_system_cohorts: true, adult_only_cohort: true)
    GrdaWarehouse::SystemCohorts::AdultOnly.create!(name: 'Adults', days_of_inactivity: 90)
    create_enrollment(client: visible_source_client, project: visible_project, entry_date: Date.current - 30.days)
    create_enrollment(client: hidden_source_client, project: hidden_project, entry_date: Date.current - 30.days)

    allow_any_instance_of(BuiltForZeroReport::WarehouseReports::BfzController).to receive(:report_visible?).and_return(true)
    allow_any_instance_of(BuiltForZeroReport::Calculator).to receive(:source_data).and_return(
      {
        visible_destination_client.id => cohort_row(visible_destination_client),
        hidden_destination_client.id => cohort_row(hidden_destination_client),
      },
    )
    Rails.cache.clear
  end

  describe 'details' do
    context 'when the user has report access but no client access' do
      before do
        grant_project_access(user, report_only_role, [visible_project], mode: :acl)
        sign_in(user)
      end

      it 'redirects without loading report data' do
        expect_any_instance_of(BuiltForZeroReport::Calculator).not_to receive(:source_data)

        get details_built_for_zero_report_warehouse_reports_bfz_index_path(details_params)

        expect(response).to redirect_to(user.my_root_path)
      end
    end

    context 'when the user has client access to one project' do
      before do
        grant_project_access(user, client_access_role, [visible_project], mode: :acl)
        sign_in(user)
      end

      it 'shows names of clients in projects the user can see and redacts the rest' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(details_params)

        expect(response).to have_http_status(:success)
        expect(name_cells_for(visible_destination_client)).to eq(['Visible', 'Alice'])
        expect(name_cells_for(hidden_destination_client)).to eq([GrdaWarehouse::PiiProvider::NAME_REDACTED] * 2)
        expect(response.body).not_to include('Bob')
      end

      it 'returns not found when the key is missing' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'adults' })

        expect(response).to have_http_status(:not_found)
      end

      it 'returns not found for a section that is not enabled' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'youth', key: 'actively_homeless' })

        expect(response).to have_http_status(:not_found)
      end

      it 'returns not found for an unknown section' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'nope', key: 'actively_homeless' })

        expect(response).to have_http_status(:not_found)
      end

      it 'returns not found for an unknown key' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'adults', key: 'nope' })

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe 'index' do
    let(:details_path) { details_built_for_zero_report_warehouse_reports_bfz_index_path }

    it 'does not link counts to the details modal for a user without client access' do
      grant_project_access(user, report_only_role, [visible_project], mode: :acl)
      sign_in(user)

      get built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'adults' })

      expect(response).to have_http_status(:success)
      expect(response.body).to include('Housing Placements')
      expect(response.body).not_to include(details_path)
      count_cell = Nokogiri::HTML(response.body).at_xpath("//td[normalize-space()='Housing Placements']/following-sibling::td[1]")
      expect(count_cell.text.strip).to match(/\A\d+\z/)
    end

    it 'links counts to the details modal for a user with client access' do
      grant_project_access(user, client_access_role, [visible_project], mode: :acl)
      sign_in(user)

      get built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'adults' })

      expect(response.body).to include(details_path)
    end
  end
end
