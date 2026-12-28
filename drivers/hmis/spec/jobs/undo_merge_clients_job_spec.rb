###
# Copyright 2016 - 2025 Green River Data Analysis, LLC
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::UndoMergeClientsJob, type: :job do
  let(:data_source) { create(:hmis_data_source) }
  let(:actor) { create(:user) }
  let(:retained_client) { create(:hmis_hud_client_complete, date_created: Time.current - 1.week, data_source: data_source) }
  let(:deleted_client) { create(:hmis_hud_client_complete, date_created: Time.current - 5.days, data_source: data_source) }
  let(:project) { create(:hmis_hud_project, data_source: data_source) }
  let!(:deleted_client_enrollment) { create(:hmis_hud_enrollment, client: deleted_client, project: project, data_source: data_source) }
  let!(:deleted_client_name) { create(:hmis_hud_custom_client_name, client: deleted_client, data_source: data_source) }
  let!(:deleted_client_file) { create(:file, :skip_validate, client_id: deleted_client.id) }
  let!(:deleted_client_ce_referral) { create(:hmis_ce_referral, data_source: data_source, client: deleted_client) }
  let(:alert_user) { create(:hmis_user) }
  let!(:deleted_client_alert) { create(:hmis_client_alert, client: deleted_client, created_by: alert_user, note: 'active alert on deleted') }
  let!(:deleted_client_expired_alert) do
    create(:hmis_client_alert, client: deleted_client, created_by: alert_user, note: 'expired alert on deleted', expiration_date: Date.current - 10.days)
  end

  describe '#perform' do
    let!(:deleted_client_service) { create(:hmis_hud_service, client: deleted_client, enrollment: deleted_client_enrollment, data_source: data_source) }
    let!(:deleted_client_exit) { create(:hmis_hud_exit, client: deleted_client, enrollment: deleted_client_enrollment, data_source: data_source) }
    let!(:retained_client_enrollment) { create(:hmis_hud_enrollment, client: retained_client, project: project, data_source: data_source) }
    # PersonalID mismatch on an enrollment outside the un-merge; the undo must not touch it
    let!(:out_of_scope_service) { create(:hmis_hud_service, :skip_validate, enrollment: retained_client_enrollment, PersonalID: 'not-in-scope', data_source: data_source) }

    before do
      Hmis::MergeClientsJob.perform_now(
        client_ids: [retained_client.id, deleted_client.id],
        actor_id: actor.id,
      )
      deleted_client.reload
    end

    it 'raises error if clients were not merged' do
      other_client = create(:hmis_hud_client_complete, data_source: data_source)
      expect do
        described_class.perform_now(
          retained_client_id: retained_client.id,
          deleted_client_id: other_client.id,
        )
      end.to raise_error(ArgumentError, 'Clients have not been merged')
    end

    it 'raises error if deleted client is not soft-deleted' do
      # Restore the deleted client first
      deleted_client.restore
      expect do
        described_class.perform_now(
          retained_client_id: retained_client.id,
          deleted_client_id: deleted_client.id,
        )
      end.to raise_error(ArgumentError, 'Deleted client is not soft-deleted')
    end

    it 'handles dry run without making changes' do
      expect(deleted_client.deleted?).to be true

      expect do
        described_class.perform_now(
          retained_client_id: retained_client.id,
          deleted_client_id: deleted_client.id,
          dry_run: true,
        )
        deleted_client.reload
      end.to not_change(Hmis::ClientMergeHistory, :count).
        and not_change { deleted_client.deleted? }.from(true)
    end

    it 'restores the deleted client' do
      expect(deleted_client.deleted?).to be true

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      deleted_client.reload
      expect(deleted_client.deleted?).to be false
    end

    it 'destroys merge history' do
      merge_history = Hmis::ClientMergeHistory.find_by!(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      expect do
        described_class.perform_now(
          retained_client_id: retained_client.id,
          deleted_client_id: deleted_client.id,
        )
      end.to change(Hmis::ClientMergeHistory, :count).by(-1)

      expect(Hmis::ClientMergeHistory.find_by(id: merge_history.id)).to be_nil
    end

    it 'unlinks clients in search after undo' do
      search_scope = Hmis::Hud::Client.hmis
      results_before = search_scope.text_searcher(deleted_client.id.to_s, sorted: false)
      expect(results_before.pluck(:id)).to include(retained_client.id)

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      results_after = search_scope.text_searcher(deleted_client.id.to_s, sorted: false)
      expect(results_after.pluck(:id)).not_to include(retained_client.id)
      expect(results_after.pluck(:id)).to include(deleted_client.id)
    end

    it 'restores client attributes from pre-merge state' do
      personal_id_before_undo = deleted_client.personal_id

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      deleted_client.reload
      expect(deleted_client.personal_id).to eq(personal_id_before_undo)
    end

    it 'transfers enrollments back to deleted client' do
      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      deleted_client_enrollment.reload
      expect(deleted_client_enrollment.personal_id).to eq(deleted_client.personal_id)
      expect(deleted_client_enrollment.client).to eq(deleted_client)
    end

    it 'moves enrollment-related records back with their enrollment, leaving other enrollments alone' do
      expect(deleted_client_service.reload.personal_id).to eq(retained_client.personal_id), 'merge should have moved service to retained client'
      expect(deleted_client_exit.reload.personal_id).to eq(retained_client.personal_id), 'merge should have moved exit to retained client'

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      expect(deleted_client_service.reload.personal_id).to eq(deleted_client.personal_id)
      expect(deleted_client_exit.reload.personal_id).to eq(deleted_client.personal_id)
      expect(out_of_scope_service.reload.personal_id).to eq('not-in-scope')
    end

    it 'restores names to deleted client' do
      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      deleted_client_name.reload
      expect(deleted_client_name.PersonalID).to eq(deleted_client.personal_id)
    end

    it 'restores files to deleted client' do
      expect(deleted_client_file.reload.client_id).to eq(retained_client.id), 'merge should have moved file to retained client'

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      deleted_client_file.reload
      expect(deleted_client_file.client_id).to eq(deleted_client.id)
    end

    it 'restores CE referrals to deleted client' do
      expect(deleted_client_ce_referral.reload.client_id).to eq(retained_client.id), 'merge should have moved referral to retained client'

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      deleted_client_ce_referral.reload
      expect(deleted_client_ce_referral.client_id).to eq(deleted_client.id)
    end

    it 'restores client alerts to deleted client' do
      expect(deleted_client_alert.reload.client_id).to eq(retained_client.id), 'merge should have moved alert to retained client'
      expect(deleted_client_expired_alert.reload.client_id).to eq(retained_client.id), 'merge should have moved expired alert to retained client'

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      expect(deleted_client_alert.reload.client_id).to eq(deleted_client.id)
      expect(deleted_client_expired_alert.reload.client_id).to eq(deleted_client.id)
      expect(deleted_client_alert.deleted_at).to be_nil
      expect(deleted_client_expired_alert.deleted_at).to be_nil
    end
  end

  describe '#perform with non-MCI external IDs' do
    let!(:retained_ids) { [create(:legacy_external_id, source: retained_client), create(:legacy_external_id, source: retained_client, namespace: 'legacy_b')] }
    let!(:deleted_ids) do
      [
        create(:legacy_external_id, source: deleted_client),
        create(:legacy_external_id, source: deleted_client, namespace: 'legacy_b'),
        create(:mci_external_id, source: deleted_client),
      ]
    end

    before do
      Hmis::MergeClientsJob.perform_now(client_ids: [retained_client.id, deleted_client.id], actor_id: actor.id)
    end

    def ids_of(client)
      HmisExternalApis::ExternalId.where(source: client).pluck(:id)
    end

    def undo(retained: retained_client, **options)
      described_class.perform_now(retained_client_id: retained.id, deleted_client_id: deleted_client.id, **options)
    end

    it 'gives each client back exactly its original IDs' do
      undo

      expect(ids_of(retained_client)).to match_array(retained_ids.map(&:id))
      expect(ids_of(deleted_client)).to match_array(deleted_ids.map(&:id))
    end

    it 'leaves an ID added after the merge on the retained client' do
      added = create(:legacy_external_id, source: retained_client)

      undo

      expect(ids_of(retained_client)).to match_array([*retained_ids.map(&:id), added.id])
    end

    it 'leaves an ID reassigned to another client after the merge' do
      unrelated = create(:hmis_hud_client_complete, data_source: data_source)
      reassigned = deleted_ids.first
      reassigned.update_column(:source_id, unrelated.id)

      undo

      expect(ids_of(unrelated)).to eq([reassigned.id])
      expect(ids_of(deleted_client)).to match_array(deleted_ids.drop(1).map(&:id))
    end

    it 'moves nothing on a dry run' do
      expect { undo(dry_run: true) }.not_to(change { ids_of(retained_client).sort })
      expect(ids_of(deleted_client)).to eq([])
    end

    it 'returns the IDs after the retained client was merged into an older client' do
      oldest_client = create(:hmis_hud_client_complete, date_created: Time.current - 2.weeks, data_source: data_source)
      Hmis::MergeClientsJob.perform_now(client_ids: [oldest_client.id, retained_client.id], actor_id: actor.id)

      undo(retained: oldest_client)

      expect(ids_of(deleted_client)).to match_array(deleted_ids.map(&:id))
      expect(ids_of(oldest_client)).to match_array(retained_ids.map(&:id))
    end
  end

  describe '#perform after a merge that moved an MCI Unique ID' do
    let!(:mci_unique_id) { create(:mci_unique_id_external_id, source: deleted_client) }

    before do
      Hmis::MergeClientsJob.perform_now(client_ids: [retained_client.id, deleted_client.id], actor_id: actor.id)
    end

    it 'returns the same row to the deleted client' do
      expect(mci_unique_id.reload.source_id).to eq(retained_client.id)

      described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id)

      expect(HmisExternalApis::ExternalId.mci_unique_ids.where(source: deleted_client).pluck(:id)).to eq([mci_unique_id.id])
    end
  end

  describe '#perform after a merge of three clients with external IDs' do
    let(:third_client) { create(:hmis_hud_client_complete, date_created: Time.current - 4.days, data_source: data_source) }
    let!(:retained_id) { create(:legacy_external_id, source: retained_client) }
    let!(:deleted_id) { create(:legacy_external_id, source: deleted_client) }
    let!(:third_id) { create(:legacy_external_id, source: third_client) }

    before do
      Hmis::MergeClientsJob.perform_now(client_ids: [retained_client.id, deleted_client.id, third_client.id], actor_id: actor.id)
    end

    it 'gives the un-merged client only its own ID' do
      described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id)

      expect(HmisExternalApis::ExternalId.where(source: deleted_client).pluck(:id)).to eq([deleted_id.id])
      expect(HmisExternalApis::ExternalId.where(source: retained_client).pluck(:id)).to contain_exactly(retained_id.id, third_id.id)
    end
  end

  describe '#perform after the merge re-keyed a soft-deleted enrollment' do
    let!(:rekeyed_enrollment) do
      create(:hmis_hud_enrollment, client: retained_client, project: project, data_source: data_source, EnrollmentID: deleted_client_enrollment.EnrollmentID).tap do |enrollment|
        enrollment.update_column(:DateDeleted, Time.current)
      end
    end
    let!(:rekeyed_exit) do
      create(:hmis_hud_exit, client: retained_client, enrollment: rekeyed_enrollment, data_source: data_source).tap do |exit|
        exit.update_column(:DateDeleted, Time.current)
      end
    end

    before do
      Hmis::MergeClientsJob.perform_now(
        client_ids: [retained_client.id, deleted_client.id],
        actor_id: actor.id,
      )
      deleted_client.reload
    end

    it 'restores the original EnrollmentID on the soft-deleted enrollment and its children' do
      original_enrollment_id = deleted_client_enrollment.EnrollmentID
      expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID).not_to eq(original_enrollment_id), 'merge should have re-keyed the enrollment'

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      expect(deleted_client_enrollment.reload.personal_id).to eq(deleted_client.personal_id)
      expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id)).to have_attributes(EnrollmentID: original_enrollment_id, PersonalID: retained_client.personal_id)
      expect(Hmis::Hud::Exit.only_deleted.find(rekeyed_exit.id).EnrollmentID).to eq(original_enrollment_id)
    end

    context 'when the re-keyed enrollment has an active child' do
      # Overrides the outer let! so the active child exists before the merge re-keys it
      let!(:rekeyed_enrollment) do
        create(:hmis_hud_enrollment, client: retained_client, project: project, data_source: data_source, EnrollmentID: deleted_client_enrollment.EnrollmentID).tap do |enrollment|
          create(:hmis_hud_service, client: retained_client, enrollment: enrollment, data_source: data_source)
          enrollment.update_column(:DateDeleted, Time.current)
        end
      end
      let(:active_service_on_rekeyed_enrollment) do
        Hmis::Hud::Service.find_by!(PersonalID: retained_client.personal_id, data_source_id: data_source.id)
      end

      it 'restores the original EnrollmentID on the active child' do
        new_enrollment_id = Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID
        expect(active_service_on_rekeyed_enrollment.EnrollmentID).to eq(new_enrollment_id), 'merge should have re-keyed the active child'

        described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id)

        expect(active_service_on_rekeyed_enrollment.reload).to have_attributes(
          EnrollmentID: deleted_client_enrollment.EnrollmentID,
          PersonalID: retained_client.personal_id,
        )
      end
    end

    context 'when the moved enrollment was soft-deleted after the merge' do
      before { Hmis::Hud::Enrollment.where(id: deleted_client_enrollment.id).update_all(DateDeleted: Time.current) }

      it 'leaves the re-keyed enrollment on its new EnrollmentID instead of colliding' do
        new_enrollment_id = Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID
        expect(Hmis::Hud::Enrollment.only_deleted.exists?(deleted_client_enrollment.id)).to be(true), 'setup should have soft-deleted the moved enrollment'

        expect do
          described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id)
        end.not_to raise_error

        expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID).to eq(new_enrollment_id)
        expect(Hmis::Hud::Exit.only_deleted.find(rekeyed_exit.id).EnrollmentID).to eq(new_enrollment_id)
      end
    end

    context 'when the moved enrollment has an active child' do
      # let! runs after the merge, so this exit is created on the moved enrollment where the merge left it
      let!(:moved_exit) { create(:hmis_hud_exit, client: retained_client, enrollment: deleted_client_enrollment.reload, data_source: data_source) }

      it 'reports in a dry run that the original EnrollmentID will be restored, without changing it' do
        new_enrollment_id = Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID
        allow(Rails.logger).to receive(:info).and_call_original
        expect(Rails.logger).to receive(:info).with("Restoring original EnrollmentID on soft-deleted enrollment #{rekeyed_enrollment.id}")

        described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id, dry_run: true)

        expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID).to eq(new_enrollment_id)
      end

      it 'restores the original EnrollmentID' do
        described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id)

        expect(moved_exit.reload.personal_id).to eq(deleted_client.personal_id)
        expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID).to eq(deleted_client_enrollment.EnrollmentID)
      end
    end

    context 'when a child of the moved enrollment was soft-deleted after the merge' do
      let!(:stray_exit) do
        create(:hmis_hud_exit, client: retained_client, enrollment: deleted_client_enrollment.reload, data_source: data_source).tap do |exit|
          exit.update_column(:DateDeleted, Time.current)
        end
      end

      it 'leaves the re-keyed enrollment on its new EnrollmentID so the stray child does not attach to it' do
        new_enrollment_id = Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID

        described_class.perform_now(retained_client_id: retained_client.id, deleted_client_id: deleted_client.id)

        expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id).EnrollmentID).to eq(new_enrollment_id)
        expect(Hmis::Hud::Exit.only_deleted.find(rekeyed_exit.id).EnrollmentID).to eq(new_enrollment_id)
        expect(Hmis::Hud::Exit.only_deleted.find(stray_exit.id).EnrollmentID).to eq(deleted_client_enrollment.EnrollmentID)
      end
    end

    context 'when the retained client was later merged into an older client' do
      let(:oldest_client) { create(:hmis_hud_client_complete, date_created: Time.current - 2.weeks, data_source: data_source) }

      before do
        Hmis::MergeClientsJob.perform_now(client_ids: [oldest_client.id, retained_client.id], actor_id: actor.id)
      end

      it 'restores the original EnrollmentID on the re-keyed enrollment left on the intermediate client' do
        original_enrollment_id = deleted_client_enrollment.EnrollmentID

        described_class.perform_now(retained_client_id: oldest_client.id, deleted_client_id: deleted_client.id)

        expect(deleted_client_enrollment.reload.personal_id).to eq(deleted_client.personal_id)
        expect(Hmis::Hud::Enrollment.only_deleted.find(rekeyed_enrollment.id)).to have_attributes(EnrollmentID: original_enrollment_id, PersonalID: retained_client.personal_id)
        expect(Hmis::Hud::Exit.only_deleted.find(rekeyed_exit.id).EnrollmentID).to eq(original_enrollment_id)
      end
    end
  end

  describe '#perform with CE enabled' do
    let(:retained_client) { create(:hmis_hud_client_with_warehouse_client, date_created: Time.current - 1.week, data_source: data_source) }
    let(:deleted_client) { create(:hmis_hud_client_with_warehouse_client, date_created: Time.current - 5.days, data_source: data_source) }

    before do
      allow_any_instance_of(Hmis::Ce::Configuration).to receive(:enabled?).and_return(true)
      Hmis::MergeClientsJob.perform_now(
        client_ids: [retained_client.id, deleted_client.id],
        actor_id: actor.id,
      )
      deleted_client.reload
      Hmis::Ce::ChangeMarker.mark_processed(Hmis::Ce::ChangeMarker.all)
    end

    it 'marks destination clients as dirty after undo' do
      expect(Hmis::Ce::ChangeMarker.dirty.count).to eq(0)
      retained_destination = retained_client.destination_client.as_warehouse

      expect do
        described_class.perform_now(
          retained_client_id: retained_client.id,
          deleted_client_id: deleted_client.id,
        )
        deleted_client.reload
      end.to change { Hmis::Ce::ChangeMarker.dirty.count }.by(2)

      dirty_trackables = Hmis::Ce::ChangeMarker.dirty.map(&:trackable)
      expect(dirty_trackables).to include(retained_destination)
      # the restored client destination is dirty too because IdentifyDuplicates ran
      expect(dirty_trackables).to include(deleted_client.destination_client.as_warehouse)
    end
  end

  describe "#perform with the retained client's service history built" do
    let(:retained_client) { create(:hmis_hud_client_with_warehouse_client, date_created: Time.current - 1.week, data_source: data_source) }
    let(:deleted_client) { create(:hmis_hud_client_with_warehouse_client, date_created: Time.current - 5.days, data_source: data_source) }
    let!(:retained_client_enrollment) { create(:hmis_hud_enrollment, client: retained_client, project: project, data_source: data_source) }
    let(:retained_destination_id) { retained_client.destination_client.id }

    def service_history_for(enrollment)
      GrdaWarehouse::ServiceHistoryEnrollment.where(
        client_id: retained_destination_id,
        data_source_id: enrollment.data_source_id,
        enrollment_group_id: enrollment.EnrollmentID,
        project_id: enrollment.ProjectID,
      )
    end

    before do
      Hmis::MergeClientsJob.perform_now(
        client_ids: [retained_client.id, deleted_client.id],
        actor_id: actor.id,
      )
      deleted_client.reload
      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
      GrdaWarehouse::WarehouseClientsProcessed.update_cached_counts(client_ids: [retained_destination_id])
    end

    it "removes the restored enrollment's rows from the retained client and keeps the retained enrollment's rows" do
      expect(service_history_for(deleted_client_enrollment).entry).to exist
      expect(service_history_for(retained_client_enrollment).entry).to exist

      described_class.perform_now(
        retained_client_id: retained_client.id,
        deleted_client_id: deleted_client.id,
      )

      expect(service_history_for(deleted_client_enrollment)).not_to exist
      expect(service_history_for(retained_client_enrollment).entry).to exist
    end
  end
end
