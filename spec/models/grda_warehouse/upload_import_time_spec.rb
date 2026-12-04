###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::Upload, type: :model do
  describe '#import_time' do
    let(:upload) { create(:grda_warehouse_upload, percent_complete: 100, completed_at: Time.current) }

    def attach_import_log(status:)
      loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: upload.data_source_id, status: status, summary: {})
      HmisCsvImporter::ImportLog.create!(data_source: upload.data_source, upload: upload, loader_log: loader_log, completed_at: Time.current)
    end

    it 'reports failed when the loader failed' do
      attach_import_log(status: :failed)

      expect(upload.reload.import_time).to eq('failed')
    end

    it 'shows the job error with details when the loader failed and the job errored' do
      attach_import_log(status: :failed)
      upload.update!(delayed_job: Delayed::Job.create!(handler: '--- {}', last_error: "Boom\nbacktrace line"))

      expect(upload.reload.import_time(details: true)).to eq('Failed with: Boom')
    end

    it 'reports a duration when the loader succeeded' do
      attach_import_log(status: :loaded)

      expect(upload.reload.import_time).to match(/ to /)
    end
  end
end
