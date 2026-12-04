###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'shared_contexts/hud_enrollment_builders'

RSpec.describe 'BuiltForZeroReport::WarehouseReports::Bfz client details', type: :request do
  include_context 'HUD enrollment builders'

  let(:report_only_role) { create(:role, can_view_all_reports: true) }
  let(:client_access_role) { create(:role, can_view_all_reports: true, can_view_clients: true, can_view_client_name: true) }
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
    allow_any_instance_of(BuiltForZeroReport::WarehouseReports::BfzController).to receive(:report_visible?).and_return(true)
    allow_any_instance_of(BuiltForZeroReport::Calculator).to receive(:source_data).and_return(
      cohort_clients.to_h { |client| [client.id, cohort_row(client)] },
    )
    Rails.cache.clear
  end

  describe 'client access by project' do
    let(:user) { create(:acl_user) }
    let!(:visible_project) { create_project(project_type: 1) }
    let!(:hidden_project) { create_project(project_type: 1) }
    let!(:visible_source_client) { create_client_with_warehouse_link(first_name: 'Visible', last_name: 'Alice') }
    let!(:hidden_source_client) { create_client_with_warehouse_link(first_name: 'Hidden', last_name: 'Bob') }
    let(:visible_destination_client) { visible_source_client.destination_client }
    let(:hidden_destination_client) { hidden_source_client.destination_client }
    let(:cohort_clients) { [visible_destination_client, hidden_destination_client] }

    before do
      create_enrollment(client: visible_source_client, project: visible_project, entry_date: Date.current - 30.days)
      create_enrollment(client: hidden_source_client, project: hidden_project, entry_date: Date.current - 30.days)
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

  describe 'restricted clients' do
    let!(:hmis_ds) { create(:hmis_primary_data_source) }
    let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
    let!(:project) { create_project(project_type: 1) }
    let!(:restricted_source_client) { create_client_with_warehouse_link(first_name: 'Restricted', last_name: 'Client') }
    let!(:open_source_client) { create_client_with_warehouse_link(first_name: 'Open', last_name: 'Doe') }
    let(:restricted_destination_client) { restricted_source_client.destination_client }
    let(:open_destination_client) { open_source_client.destination_client }
    let(:cohort_clients) { [restricted_destination_client, open_destination_client] }

    before do
      create_enrollment(client: restricted_source_client, project: project, entry_date: Date.current - 30.days)
      create_enrollment(client: open_source_client, project: project, entry_date: Date.current - 30.days)
      Hmis::Hud::Client.find(restricted_source_client.id).mark_as_restricted!(user: hmis_user)
    end

    context 'with a legacy role and access group on the project' do
      let(:user) { create(:user) }

      before do
        grant_project_access(user, client_access_role, [project], mode: :legacy)
        sign_in(user)
      end

      it 'redacts the restricted client and shows the unrestricted client' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(details_params)

        expect(response).to have_http_status(:success)
        expect(response.body).not_to include('Restricted')
        expect(name_cells_for(restricted_destination_client)).to eq([GrdaWarehouse::PiiProvider::NAME_REDACTED] * 2)
        expect(name_cells_for(open_destination_client)).to eq(['Open', 'Doe'])
        expect(response.body.scan(GrdaWarehouse::PiiProvider::NAME_REDACTED).size).to eq(2)
      end
    end

    context 'with an ACL user who can view restricted clients at the project' do
      let(:user) { create(:acl_user) }
      let(:restricted_role) { create(:role, can_view_all_reports: true, can_view_clients: true, can_view_client_name: true, can_view_restricted_clients: true) }

      before do
        grant_project_access(user, restricted_role, [project], mode: :acl)
        sign_in(user)
      end

      it 'shows the restricted client' do
        get details_built_for_zero_report_warehouse_reports_bfz_index_path(details_params)

        expect(name_cells_for(restricted_destination_client)).to eq(['Restricted', 'Client'])
        expect(name_cells_for(open_destination_client)).to eq(['Open', 'Doe'])
        expect(response.body).not_to include(GrdaWarehouse::PiiProvider::NAME_REDACTED)
      end
    end
  end
end
