###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Importing::HudZip::HmisAutoMigrateJob, type: :job do
  let(:data_source) { create(:source_data_source) }
  let(:upload) { create(:grda_warehouse_upload, data_source: data_source) }
  let(:lock_name) { GrdaWarehouse::DataSource.import_advisory_lock_name(data_source.id) }
  let(:importer_class) { class_double('Importers::HmisAutoMigrate::UploadedZip').as_stubbed_const }
  let(:importer) { instance_double('Importers::HmisAutoMigrate::UploadedZip', 'active_job=': nil, import!: nil) }
  let(:job) { described_class.new(upload_id: upload.id, data_source_id: data_source.id) }

  before do
    allow(importer_class).to receive(:new).and_return(importer)
    allow(job).to receive(:requeue_at)
  end

  it 'hands itself to the importer so the import can check for a stop' do
    job.perform_now
    expect(importer).to have_received(:active_job=).with(job)
  end

  it 'discards the job and releases the data source lock when the import is stopped' do
    lock_held_during_import = nil
    allow(importer).to receive(:import!) do
      lock_held_during_import = GrdaWarehouse::DataSource.advisory_lock_exists?(lock_name)
      raise ApplicationJob::JobCancelled, 'Job 1 cancelled'
    end

    job.perform_now

    expect(lock_held_during_import).to be(true)
    expect(GrdaWarehouse::DataSource.advisory_lock_exists?(lock_name)).to be(false)
    expect(job).not_to have_received(:requeue_at)
  end
end
