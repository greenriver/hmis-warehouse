###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# For WarehouseReports::RunChronicJob and RunHudChronicJob. The including spec defines
# `report_filter` (filter params without :name).
RSpec.shared_examples 'a chronic report job name filter' do |chronic_factory:, report_class:|
  let(:chronic_factory) { chronic_factory }
  let(:report_class) { report_class }
  let!(:hmis_ds) { create(:hmis_primary_data_source) }
  let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
  let!(:enrolled_project) { create(:hud_project, data_source: hmis_ds) }
  let!(:other_project) { create(:hud_project, data_source: hmis_ds) }
  let(:viewer_role) { create(:role, can_view_clients: true, can_view_restricted_clients: true) }
  let(:report_date) { Date.current }
  let(:runner) { create(:acl_user) }

  let!(:restricted_destination) { chronic_destination(first_name: 'Restrictedfirst') }
  let!(:open_destination) { chronic_destination(first_name: 'Openfirst') }

  # Both clients share the last name searched for; only the first is restricted in HMIS.
  def chronic_destination(first_name:)
    source = create(:hmis_hud_client, data_source: hmis_ds, first_name: first_name, last_name: 'Chroniclast')
    destination = create(:grda_warehouse_hud_client, FirstName: first_name, LastName: 'Chroniclast')
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, data_source_id: hmis_ds.id, id_in_source: source.id.to_s)
    create(:hud_enrollment, data_source_id: hmis_ds.id, PersonalID: source.PersonalID, ProjectID: enrolled_project.ProjectID)
    create(chronic_factory, client_id: destination.id, date: report_date, age: 40, days_in_last_three_years: 400)
    she = create(:she_entry, client: destination, project_type: 1)
    create(:service_history_service, client_id: destination.id, service_history_enrollment_id: she.id, record_type: 'service', date: report_date, project_type: 1, homeless: true, literally_homeless: true)
    source.mark_as_restricted!(user: hmis_user) if first_name == 'Restrictedfirst'
    destination
  end

  def run_report_named(name)
    described_class.perform_now({ filter: report_filter.merge(on: report_date.to_s, name: name), current_user_id: runner.id })
    report_class.last.data.map { |row| row['id'] }
  end

  it 'includes a restricted client matched by name when the runner can view restricted clients at its project' do
    grant_project_access(runner, viewer_role, [enrolled_project], mode: :acl)

    expect(run_report_named('Chroniclast')).to contain_exactly(restricted_destination.id, open_destination.id)
  end

  it 'leaves out a restricted client matched by name when the runner holds the permission only at another project' do
    grant_project_access(runner, viewer_role, [other_project], mode: :acl)

    expect(run_report_named('Chroniclast')).to contain_exactly(open_destination.id)
  end
end
