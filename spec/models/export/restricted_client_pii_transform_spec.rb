###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Export::RestrictedClientPiiTransform, type: :model do
  let!(:warehouse_ds) { create(:destination_data_source) }
  let!(:source_ds) { create(:source_data_source) }
  let!(:aged_source) { create(:grda_warehouse_hud_client, data_source: source_ds, FirstName: 'Zzaged', MiddleName: 'Q', LastName: 'Zzout', NameSuffix: 'Jr', SSN: '999887777', SSNDataQuality: 1) }
  let!(:aged_destination) { create(:grda_warehouse_hud_client, data_source: warehouse_ds, FirstName: 'Zzaged', MiddleName: 'Q', LastName: 'Zzout', NameSuffix: 'Jr', SSN: '999887777', SSNDataQuality: 1) }
  let!(:current_source) { create(:grda_warehouse_hud_client, data_source: source_ds, FirstName: 'Zzcurrent', LastName: 'Zzout', SSN: '111223333', SSNDataQuality: 1) }
  let!(:current_destination) { create(:grda_warehouse_hud_client, data_source: warehouse_ds, FirstName: 'Zzcurrent', LastName: 'Zzout', SSN: '111223333', SSNDataQuality: 1) }

  let(:export) { build(:grda_warehouse_hmis_export, hash_status: 1, faked_pii: false) }
  let(:redacted) { GrdaWarehouse::PiiProvider::REDACTED }

  subject(:transform) { described_class.new(export: export, client_scope: GrdaWarehouse::Hud::Client.all) }

  before do
    link(aged_destination, aged_source)
    link(current_destination, current_source)
    GrdaWarehouse::ClientRetentionMark.create!(client_id: aged_source.id, marked_on: Date.current, last_activity_on: 10.years.ago.to_date, retention_years: 7)
  end

  def link(destination, source)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, data_source_id: source.data_source_id, id_in_source: source.PersonalID)
  end

  it 'redacts name and SSN, and keeps DOB, on the destination of a retention-marked source' do
    row = transform.process(aged_destination)

    expect(row).to have_attributes(FirstName: redacted, MiddleName: redacted, LastName: redacted, NameSuffix: redacted, SSN: nil, SSNDataQuality: 99)
    expect(row.DOB).to eq(aged_destination.DOB)
  end

  it 'issues no queries per row once the sets are loaded' do
    transform

    expect do
      transform.process(aged_destination)
      transform.process(current_destination)
    end.not_to make_database_queries
  end

  it 'leaves an unmarked client in the same export untouched' do
    expect(transform.process(current_destination)).to have_attributes(FirstName: 'Zzcurrent', LastName: 'Zzout', SSN: '111223333', SSNDataQuality: 1)
  end

  context 'with a restricted client' do
    let!(:restricted_source) { create(:grda_warehouse_hud_client, data_source: source_ds, FirstName: 'Zzlocked', LastName: 'Zzout', SSN: '555667777', SSNDataQuality: 1) }
    let!(:restricted_destination) { create(:grda_warehouse_hud_client, data_source: warehouse_ds, FirstName: 'Zzlocked', LastName: 'Zzout', SSN: '555667777', SSNDataQuality: 1) }
    let!(:p1) { create(:hud_project, data_source: source_ds) }
    let!(:p2) { create(:hud_project, data_source: source_ds) }
    let(:viewer_role) { create(:role, can_view_clients: true, can_view_restricted_clients: true) }
    let(:viewer) { create(:acl_user) }

    def transform_for(export_user)
      described_class.new(export: build(:grda_warehouse_hmis_export, hash_status: 1, faked_pii: false, user: export_user), client_scope: GrdaWarehouse::Hud::Client.all)
    end

    before do
      link(restricted_destination, restricted_source)
      create(:hud_enrollment, data_source_id: source_ds.id, PersonalID: restricted_source.PersonalID, ProjectID: p1.ProjectID)
      Hmis::RestrictedRecord.create!(
        restrictable_id: restricted_source.id,
        restrictable_type: Hmis::RestrictedRecord::CLIENT_RESTRICTABLE_TYPE,
        data_source_id: source_ds.id,
        created_by: Hmis::User.find(viewer.id),
      )
    end

    it 'leaves name and SSN for an export run by a user with the permission at the client\'s project' do
      grant_project_access(viewer, viewer_role, [p1], mode: :acl)

      expect(transform_for(viewer).process(restricted_destination)).to have_attributes(FirstName: 'Zzlocked', LastName: 'Zzout', SSN: '555667777', SSNDataQuality: 1)
    end

    it 'redacts them for an export run by a user whose permission is at another project' do
      grant_project_access(viewer, viewer_role, [p2], mode: :acl)

      expect(transform_for(viewer).process(restricted_destination)).to have_attributes(FirstName: redacted, LastName: redacted, SSN: nil, SSNDataQuality: 99)
    end

    it 'redacts them for an export with no user' do
      grant_project_access(viewer, viewer_role, [p1], mode: :acl)

      expect(transform_for(nil).process(restricted_destination)).to have_attributes(FirstName: redacted, LastName: redacted, SSN: nil, SSNDataQuality: 99)
    end

    it 'redacts a restricted client whose identity is also retention-inactive, even for a user with the permission' do
      GrdaWarehouse::ClientRetentionMark.create!(client_id: restricted_source.id, marked_on: Date.current, last_activity_on: 10.years.ago.to_date, retention_years: 7)
      grant_project_access(viewer, viewer_role, [p1], mode: :acl)

      expect(transform_for(viewer).process(restricted_destination)).to have_attributes(FirstName: redacted, LastName: redacted, SSN: nil, SSNDataQuality: 99)
    end

    it 'adds no queries for an export user without the permission' do
      plain_user = create(:acl_user)
      plain_user.policy_context.restricted_client_project_ids
      baseline = count_database_queries { transform_for(nil) }

      expect(count_database_queries { transform_for(plain_user) }).to eq(baseline)
    end

    it 'issues no queries per row for a user with the permission once the sets are loaded' do
      grant_project_access(viewer, viewer_role, [p1], mode: :acl)
      viewer_transform = transform_for(viewer)

      expect do
        viewer_transform.process(restricted_destination)
        viewer_transform.process(aged_destination)
      end.not_to make_database_queries
    end
  end

  it 'leaves a marked client alone in a hashed export' do
    hashed = described_class.new(export: build(:grda_warehouse_hmis_export, hash_status: 4, faked_pii: false), client_scope: GrdaWarehouse::Hud::Client.all)

    expect(hashed.process(aged_destination)).to have_attributes(FirstName: 'Zzaged', SSN: '999887777')
  end
end
