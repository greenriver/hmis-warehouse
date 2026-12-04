###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

module Importing
  module HudZip
    RSpec.describe ResumeHmisImportJob, type: :job do
      let!(:data_source) { create(:grda_warehouse_data_source) }
      let!(:loader_log) do
        HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: :loaded, summary: {}, version: '2024')
      end
      let!(:importer_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'resuming', completed_at: nil) }
      let!(:import) do
        create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, loader_log_id: loader_log.id, completed_at: nil)
      end
      let(:lock_name) { GrdaWarehouse::DataSource.import_advisory_lock_name(data_source.id) }
      let(:importer_class) { class_double('HmisCsvImporter::Importer::Importer').as_stubbed_const }
      let(:importer) { instance_double('HmisCsvImporter::Importer::Importer') }

      before do
        allow(importer_class).to receive(:new).with(loader_id: loader_log.id, data_source_id: data_source.id).and_return(importer)
        allow(importer).to receive(:importer_log=)
        allow(importer).to receive(:resume!)
      end

      it 'resumes the import while holding the data source import lock' do
        lock_held_during_resume = nil
        allow(importer).to receive(:resume!) do
          lock_held_during_resume = GrdaWarehouse::DataSource.advisory_lock_exists?(lock_name)
        end

        described_class.perform_now(import_id: import.id)

        expect(importer).to have_received(:resume!)
        expect(lock_held_during_resume).to be(true)
      end

      it 'requeues instead of resuming while another import of the data source holds the lock' do
        allow(GrdaWarehouse::DataSource).to receive(:with_advisory_lock).and_call_original
        allow(GrdaWarehouse::DataSource).to receive(:with_advisory_lock).with(lock_name, timeout_seconds: 60).and_return(false)
        job = described_class.new(import_id: import.id)
        allow(job).to receive(:requeue_at)

        job.perform_now

        expect(importer).not_to have_received(:resume!)
        expect(job).to have_received(:requeue_at).with(be_within(1.minute).of(described_class::WAIT_MINUTES.minutes.from_now), anything)
        expect(importer_log.reload.status).to eq('resuming')
      end

      it 'returns the import to paused without resuming when a later import for the data source has completed' do
        create(:hmis_csv_importer_log, data_source: data_source, status: 'complete')

        described_class.perform_now(import_id: import.id)

        expect(importer).not_to have_received(:resume!)
        expect(importer_log.reload.status).to eq('paused')
        expect(import.reload.completed_at).to be_present
      end
    end
  end
end
