###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

module Importing
  module HudZip
    RSpec.describe FetchAndImportJob, type: :job do
      describe '#_perform' do
        let(:data_source) { create(:grda_warehouse_data_source) }
        let(:options) { { data_source_id: data_source.id, region: 'x', bucket_name: 'x', path: 'x' } }
        let(:importer_class_name) { 'Importers::HmisAutoMigrate::S3' }
        let(:importer_class) { class_double(importer_class_name).as_stubbed_const }
        let(:importer_instance) { instance_double(importer_class_name) }

        before do
          allow(importer_class).to receive(:new).with(options).and_return(importer_instance)
          allow(importer_instance).to receive(:import!)
          allow(importer_instance).to receive(:active_job=)
        end

        it 'calls the importer' do
          job = described_class.new
          job._perform(klass: importer_class_name, options: options)
          expect(importer_instance).to have_received(:import!)
          expect(importer_instance).to have_received(:active_job=).with(job)
        end

        context 'when the import is stopped' do
          let(:lock_name) { GrdaWarehouse::DataSource.import_advisory_lock_name(data_source.id) }
          let(:job) { described_class.new(klass: importer_class_name, options: options) }

          before do
            allow(job).to receive(:requeue_at)
            allow(importer_instance).to receive(:import!).and_raise(ApplicationJob::JobCancelled, 'Job 1 cancelled')
          end

          it 'releases the data source lock and does not requeue' do
            job.perform_now

            expect(GrdaWarehouse::DataSource.advisory_lock_exists?(lock_name)).to be(false)
            expect(job).not_to have_received(:requeue_at)
          end

          it 'leaves the maintenance run incomplete so the stalled-import alert can fire' do
            expect { job.perform_now }.to change(GrdaWarehouse::Tasks::SystemMaintenanceTaskRun, :count).by(1)

            expect(GrdaWarehouse::Tasks::SystemMaintenanceTaskRun.order(:id).last.completed_at).to be_nil
          end
        end
      end
    end
  end
end
