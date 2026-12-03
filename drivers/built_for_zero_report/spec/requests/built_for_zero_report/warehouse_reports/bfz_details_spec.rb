###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'shared_contexts/hud_enrollment_builders'

RSpec.describe 'BuiltForZeroReport::WarehouseReports::Bfz#details', type: :request do
  include_context 'HUD enrollment builders'

  let(:role) { create(:role, can_view_all_reports: true, can_view_clients: true, can_view_client_name: true) }

  let!(:hmis_ds) { create(:hmis_primary_data_source) }
  let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
  let!(:project) { create_project(project_type: 1) }
  let!(:restricted_source_client) { create_client_with_warehouse_link(first_name: 'Restricted', last_name: 'Client') }
  let!(:open_source_client) { create_client_with_warehouse_link(first_name: 'Open', last_name: 'Doe') }
  let(:restricted_destination_client) { restricted_source_client.destination_client }
  let(:open_destination_client) { open_source_client.destination_client }

  def name_cells_for(client)
    cells = Nokogiri::HTML(response.body).css('td').map { |td| td.text.strip }
    index = cells.index(client.id.to_s)
    raise "no row for client #{client.id}" unless index

    cells[index + 1, 2]
  end

  before do
    GrdaWarehouse::Config.where(id: 1).first_or_create.update!(enable_system_cohorts: true, adult_only_cohort: true)
    GrdaWarehouse::SystemCohorts::AdultOnly.create!(name: 'Adults', days_of_inactivity: 90)
    create_enrollment(client: restricted_source_client, project: project, entry_date: Date.current - 30.days)
    create_enrollment(client: open_source_client, project: project, entry_date: Date.current - 30.days)
    Hmis::Hud::Client.find(restricted_source_client.id).mark_as_restricted!(user: hmis_user)

    allow_any_instance_of(BuiltForZeroReport::WarehouseReports::BfzController).to receive(:report_visible?).and_return(true)
    allow_any_instance_of(BuiltForZeroReport::Calculator).to receive(:source_data).and_return(
      {
        restricted_destination_client.id => { client_id: restricted_destination_client.id, first_name: 'Restricted', last_name: 'Client', change: 'create', reason: 'Newly identified', changed_at: Date.current },
        open_destination_client.id => { client_id: open_destination_client.id, first_name: 'Open', last_name: 'Doe', change: 'create', reason: 'Newly identified', changed_at: Date.current },
      },
    )
    Rails.cache.clear
  end

  context 'with a legacy role and access group on the project' do
    before do
      grant_project_access(user, role, [project], mode: :legacy)
      sign_in(user)
    end

    it 'redacts the restricted client and shows the unrestricted client' do
      get details_built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'adults', key: 'actively_homeless' })

      expect(response).to have_http_status(:success)
      expect(response.body).not_to include('Restricted')
      expect(name_cells_for(restricted_destination_client)).to eq([GrdaWarehouse::PiiProvider::NAME_REDACTED] * 2)
      expect(name_cells_for(open_destination_client)).to eq(['Open', 'Doe'])
      expect(response.body.scan(GrdaWarehouse::PiiProvider::NAME_REDACTED).size).to eq(2)
    end
  end

  context 'with an ACL user who can view restricted clients at the project' do
    let(:user) { create(:acl_user) }
    let(:role) { create(:role, can_view_all_reports: true, can_view_clients: true, can_view_client_name: true, can_view_restricted_clients: true) }

    before do
      grant_project_access(user, role, [project], mode: :acl)
      sign_in(user)
    end

    it 'shows the restricted client' do
      get details_built_for_zero_report_warehouse_reports_bfz_index_path(report: { section: 'adults', key: 'actively_homeless' })

      expect(name_cells_for(restricted_destination_client)).to eq(['Restricted', 'Client'])
      expect(name_cells_for(open_destination_client)).to eq(['Open', 'Doe'])
      expect(response.body).not_to include(GrdaWarehouse::PiiProvider::NAME_REDACTED)
    end
  end
end
