###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Cancelling a running HMIS import job' do
  around do |example|
    previous_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :delayed_job
    example.run
  ensure
    ActiveJob::Base.queue_adapter = previous_adapter
  end

  def running_row(active_job)
    Delayed::Job.find(active_job.provider_job_id).tap { |row| row.update!(locked_at: Time.current, locked_by: 'spec worker') }
  end

  {
    Importing::HudZip::HmisAutoMigrateJob => { upload_id: 1, data_source_id: 1 },
    Importing::HudZip::FetchAndImportJob => { klass: 'Importers::HmisAutoMigrate::S3', options: { data_source_id: 1 } },
    Importing::HudZip::ResumeHmisImportJob => { import_id: 1 },
  }.each do |job_class, args|
    it "allows cancelling a running #{job_class.name}" do
      expect(running_row(job_class.perform_later(**args)).cancellable?).to be(true)
    end
  end

  it 'still refuses to cancel a running job without checkpoints' do
    expect(running_row(Importing::RunDailyImportsJob.perform_later).cancellable?).to be(false)
  end
end
