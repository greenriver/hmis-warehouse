###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'ServiceScanning::ScannerIdsController#index client search', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:hmis_ds) { create(:hmis_primary_data_source) }
  let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
  let!(:enrolled_project) { create(:hud_project, data_source: hmis_ds) }
  let!(:other_project) { create(:hud_project, data_source: hmis_ds) }
  let(:search_role) { create(:role, can_use_service_register: true, can_view_clients: true, can_search_own_clients: true, can_view_client_name: true) }
  let(:viewer_role) { create(:role, can_view_restricted_clients: true) }

  let!(:restricted_destination) { linked_destination(first_name: 'Restrictedfirst') }
  let!(:open_destination) { linked_destination(first_name: 'Openfirst') }

  # Both share the last name searched for; only the first is restricted in HMIS.
  def linked_destination(first_name:)
    source = create(:hmis_hud_client, data_source: hmis_ds, first_name: first_name, last_name: 'Zzscanner')
    destination = create(:grda_warehouse_hud_client, FirstName: first_name, LastName: 'Zzscanner')
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, data_source_id: hmis_ds.id, id_in_source: source.id.to_s)
    create(:hud_enrollment, data_source_id: hmis_ds.id, PersonalID: source.PersonalID, ProjectID: enrolled_project.ProjectID)
    source.mark_as_restricted!(user: hmis_user) if first_name == 'Restrictedfirst'
    destination
  end

  def search_results_body
    get service_scanning_scanner_ids_path(q: 'Zzscanner')
    response.body
  end

  before do
    Collection.maintain_system_groups
    grant_project_access(user, search_role, [enrolled_project], mode: :acl)
    sign_in user
  end

  it 'finds the restricted client by name when the user can view restricted clients at its project' do
    grant_project_access(user, viewer_role, [enrolled_project], mode: :acl)

    body = search_results_body

    expect(body).to include(service_scanning_scanner_id_path(restricted_destination))
    expect(body).to include(service_scanning_scanner_id_path(open_destination))
  end

  it 'omits the restricted client when the user can view restricted clients only at another project' do
    grant_project_access(user, viewer_role, [other_project], mode: :acl)

    body = search_results_body

    expect(body).not_to include(service_scanning_scanner_id_path(restricted_destination))
    expect(body).to include(service_scanning_scanner_id_path(open_destination))
  end
end
