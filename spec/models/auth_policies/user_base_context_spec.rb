###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::AuthPolicies::UserBaseContext do
  let(:user) { create(:user) }
  let(:context) { described_class.new(user) }
  let!(:hmis_ds) { create(:hmis_primary_data_source) }
  let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
  let!(:source_client) { create(:hmis_hud_client, data_source: hmis_ds) }
  let!(:destination_client) { create(:grda_warehouse_hud_client) }

  before do
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: source_client.id, data_source_id: hmis_ds.id, id_in_source: source_client.id.to_s)
  end

  describe '#client_restricted?' do
    it 'returns false for an unrestricted client' do
      expect(context.client_restricted?(destination_client.id)).to eq(false)
    end

    it 'returns true once the client is restricted, checking by destination id' do
      source_client.mark_as_restricted!(user: hmis_user)
      expect(context.client_restricted?(destination_client.id)).to eq(true)
    end

    it 'returns true once the client is restricted, checking by source id' do
      source_client.mark_as_restricted!(user: hmis_user)
      expect(context.client_restricted?(source_client.id)).to eq(true)
    end

    it 'returns true once a source client has a retention mark, checking by destination id' do
      GrdaWarehouse::ClientRetentionMark.create!(client_id: source_client.id, marked_on: Date.current, last_activity_on: 10.years.ago.to_date, retention_years: 7)
      expect(context.client_restricted?(destination_client.id)).to eq(true)
    end

    it 'returns false for a nil id' do
      expect(context.client_restricted?(nil)).to eq(false)
    end
  end

  describe '#client_restricted? with can_view_restricted_clients' do
    let!(:p1) { create(:hud_project, data_source: hmis_ds) }
    let!(:p2) { create(:hud_project, data_source: hmis_ds) }
    let!(:p3) { create(:hud_project, data_source: hmis_ds) }
    let!(:sibling_source) { create(:hmis_hud_client, data_source: hmis_ds) }
    let(:viewer_role) { create(:role, can_view_clients: true, can_view_restricted_clients: true) }
    let(:plain_role) { create(:role, can_view_clients: true) }

    def enroll(client, project)
      create(:hud_enrollment, data_source_id: hmis_ds.id, PersonalID: client.PersonalID, ProjectID: project.ProjectID)
    end

    def link(destination, source)
      GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, data_source_id: hmis_ds.id, id_in_source: source.id.to_s)
    end

    before do
      link(destination_client, sibling_source)
      enroll(source_client, p1)
      enroll(sibling_source, p2)
    end

    [:acl, :legacy].each do |mode|
      context "with #{mode} access" do
        let(:viewer) { create(mode == :acl ? :acl_user : :user) }
        let(:viewer_context) { viewer.policy_context }

        context 'when the source is restricted in HMIS' do
          before { source_client.mark_as_restricted!(user: hmis_user) }

          it 'is not restricted by destination id when the permission is at a project the restricted source is enrolled in' do
            grant_project_access(viewer, viewer_role, [p1], mode: mode)
            expect(viewer_context.client_restricted?(destination_client.id)).to eq(false)
          end

          it 'is not restricted by source id when the permission is at a project the restricted source is enrolled in' do
            grant_project_access(viewer, viewer_role, [p1], mode: mode)
            expect(viewer_context.client_restricted?(source_client.id)).to eq(false)
          end

          it 'is not restricted when the permission is at a project only a sibling source is enrolled in' do
            grant_project_access(viewer, viewer_role, [p2], mode: mode)
            expect(viewer_context.client_restricted?(destination_client.id)).to eq(false)
          end

          it 'stays restricted when the permission is only at a project no identity member is enrolled in' do
            grant_project_access(viewer, viewer_role, [p3], mode: mode)
            expect(viewer_context.client_restricted?(destination_client.id)).to eq(true)
          end

          it 'stays restricted with project access but without the permission' do
            grant_project_access(viewer, plain_role, [p1], mode: mode)
            expect(viewer_context.client_restricted?(destination_client.id)).to eq(true)
          end

          it 'stays restricted when the identity also has a retention mark' do
            GrdaWarehouse::ClientRetentionMark.create!(client_id: sibling_source.id, marked_on: Date.current, last_activity_on: 10.years.ago.to_date, retention_years: 7)
            grant_project_access(viewer, viewer_role, [p1], mode: mode)
            expect(viewer_context.client_restricted?(destination_client.id)).to eq(true)
          end

          it 'answers a preloaded page of permitted clients without one-at-a-time lookups' do
            extra = Array.new(GrdaWarehouse::AuthPolicies::PreloadMissTracker::THRESHOLD + 1) do
              source = create(:hmis_hud_client, data_source: hmis_ds)
              destination = create(:grda_warehouse_hud_client)
              link(destination, source)
              enroll(source, p1)
              source.mark_as_restricted!(user: hmis_user)
              destination
            end
            destination_ids = [destination_client.id] + extra.map(&:id)
            grant_project_access(viewer, viewer_role, [p1], mode: mode)

            viewer_context.preload_client_restrictions(destination_ids)
            expect(destination_ids.map { |id| viewer_context.client_restricted?(id) }).to eq(Array.new(destination_ids.size, false))
          end
        end

        it 'is not restricted when the restriction is a warehouse mark on the destination' do
          DestinationClientRestriction.new(destination_client).restrict!(user: viewer)
          grant_project_access(viewer, viewer_role, [p1], mode: mode)
          expect(viewer_context.client_restricted?(destination_client.id)).to eq(false)
        end
      end
    end
  end
end
