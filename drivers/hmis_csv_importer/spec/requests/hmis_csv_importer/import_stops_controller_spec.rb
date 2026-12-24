###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::ImportStopsController, type: :request do
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:other_data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let(:role) { create(:role, can_view_imports: true, can_upload_hud_zips: true) }
  let!(:collection) { create(:collection) }
  let!(:upload) { create(:grda_warehouse_upload, data_source: data_source) }
  # cleaning is the last importer status before ingest, so the import can still be stopped
  let!(:importer_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'cleaning', completed_at: nil) }
  let!(:running_import) do
    create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, upload: upload, completed_at: nil, type: 'HmisCsvImporter::ImportLog')
  end
  let!(:running_row) do
    previous_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :delayed_job
    queued = Importing::HudZip::HmisAutoMigrateJob.perform_later(upload_id: upload.id, data_source_id: data_source.id)
    ActiveJob::Base.queue_adapter = previous_adapter
    Delayed::Job.find(queued.provider_job_id).tap do |row|
      row.update!(locked_at: Time.current, locked_by: 'spec worker')
      upload.update!(delayed_job_id: row.id)
    end
  end

  def stop_link
    Nokogiri::HTML(response.body).at_css("a[href='#{hmis_csv_importer_import_stop_path(running_import)}']")
  end

  def page
    Nokogiri::HTML(response.body)
  end

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  it 'shows an enabled Stop button that warns before stopping' do
    get import_path(running_import)
    expect(stop_link['data-confirm']).to eq(HmisCsvImporter::Importer::ImporterLog::STOP_WARNING)
  end

  it 'submits the Stop link as a PUT' do
    get import_path(running_import)
    expect(stop_link['data-method']).to eq('put')
  end

  it 'does not stop the import on a GET to the stop path' do
    get hmis_csv_importer_import_stop_path(running_import)

    expect(response).to have_http_status(:not_found)
    expect(running_row.reload.cancellation_requested_at).to be_nil
  end

  context 'with forgery protection on' do
    around do |example|
      forgery = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ActionController::Base.allow_forgery_protection = forgery
    end

    it 'does not stop the import when the request has no authenticity token' do
      put hmis_csv_importer_import_stop_path(running_import)

      expect(response).to have_http_status(:unprocessable_content)
      expect(running_row.reload.cancellation_requested_at).to be_nil
    end
  end

  it 'requests a stop on the running job and returns to the import log' do
    put hmis_csv_importer_import_stop_path(running_import)

    expect(running_row.reload.cancellation_requested_at).to be_within(1.minute).of(Time.current)
    expect(response).to redirect_to(import_path(running_import))
  end

  it 'shows a data source name containing markup as text in the confirmation' do
    markup_name = '<a href="https://example.com">x</a>'
    data_source.update!(name: markup_name)

    put hmis_csv_importer_import_stop_path(running_import)
    follow_redirect!

    alert = page.at_css('.alert.notice')
    expect(alert.at_css('a[href="https://example.com"]')).to be_nil
    expect(alert.text).to include("Stop requested for the import from #{markup_name}.")
  end

  it 'logs who requested the stop' do
    allow(Rails.logger).to receive(:info).and_call_original

    put hmis_csv_importer_import_stop_path(running_import)

    expect(Rails.logger).to have_received(:info).with("Stop requested for import #{running_import.id} (data source #{data_source.id}) by user #{user.id} (#{user.name})")
  end

  it 'logs the impersonator and the impersonated user when an admin stops the import while impersonating' do
    admin = create(:user).tap { |u| u.legacy_roles << create(:admin_role, can_impersonate_users: true) }
    sign_in admin
    post impersonate_admin_user_path(admin, become_id: user.id)
    allow(Rails.logger).to receive(:info).and_call_original

    put hmis_csv_importer_import_stop_path(running_import)

    expect(Rails.logger).to have_received(:info).with("Stop requested for import #{running_import.id} (data source #{data_source.id}) by user #{admin.id} as #{user.id} (#{user.name})")
  end

  it 'shows Stop requested instead of the button once a stop is requested' do
    running_row.update!(cancellation_requested_at: Time.current)
    get import_path(running_import)

    expect(stop_link).to be_nil
    expect(page.at_css('span.text-muted')&.text&.strip).to eq('Stop requested')
  end

  it 'redirects with an already-requested notice for a second request and keeps the first request time' do
    put hmis_csv_importer_import_stop_path(running_import)
    first_requested_at = running_row.reload.cancellation_requested_at

    put hmis_csv_importer_import_stop_path(running_import)

    expect(response).to redirect_to(import_path(running_import))
    expect(flash[:notice]).to eq('A stop was already requested for this import.')
    expect(running_row.reload.cancellation_requested_at).to eq(first_requested_at)
  end

  it 'redirects with a not-running notice for a paused import' do
    importer_log.update!(status: 'paused')

    put hmis_csv_importer_import_stop_path(running_import)

    expect(response).to redirect_to(import_path(running_import))
    expect(flash[:notice]).to eq('This import is no longer running.')
    expect(running_row.reload.cancellation_requested_at).to be_nil
  end

  it 'redirects with a not-running notice when the job has failed' do
    running_row.update!(failed_at: Time.current)

    put hmis_csv_importer_import_stop_path(running_import)

    expect(response).to redirect_to(import_path(running_import))
    expect(flash[:notice]).to eq('This import is no longer running.')
    expect(running_row.reload.cancellation_requested_at).to be_nil
  end

  it 'redirects with a not-running notice when the job row is already gone' do
    running_row.destroy!

    put hmis_csv_importer_import_stop_path(running_import)

    expect(response).to redirect_to(import_path(running_import))
    expect(flash[:notice]).to eq('This import is no longer running.')
  end

  it 'redirects with a not-running notice when the job row is deleted between the lookup and the lock' do
    deleted = false
    subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
      next if deleted || !payload[:sql].include?('FROM "delayed_jobs"')

      deleted = true
      Delayed::Job.where(id: running_row.id).delete_all
    end

    begin
      put hmis_csv_importer_import_stop_path(running_import)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    expect(deleted).to be(true)
    expect(response).to redirect_to(import_path(running_import))
    expect(flash[:notice]).to eq('This import is no longer running.')
  end

  it 'reports not running and leaves the job alone when the upload points at a job that is not an import job' do
    stub_const('InterruptibleSpecJob', Class.new(ApplicationJob) do
      def self.interruptible?
        true
      end

      def perform
      end
    end)
    previous_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :delayed_job
    other_row = Delayed::Job.find(InterruptibleSpecJob.perform_later.provider_job_id)
    ActiveJob::Base.queue_adapter = previous_adapter
    other_row.update!(locked_at: Time.current, locked_by: 'spec worker')
    upload.update!(delayed_job_id: other_row.id)

    put hmis_csv_importer_import_stop_path(running_import)

    expect(response).to redirect_to(import_path(running_import))
    expect(flash[:notice]).to eq('This import is no longer running.')
    expect(other_row.reload.cancellation_requested_at).to be_nil
  end

  context 'when ingest has started' do
    before { importer_log.update!(status: 'importing') }

    it 'shows a disabled Stop button that explains why and cannot submit' do
      get import_path(running_import)

      button = page.at_css('button[disabled]')
      expect(button.text.strip).to eq('Stop Import')
      expect(button['title']).to eq(HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE)
      expect(page.text).to include(HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE)
      expect(stop_link).to be_nil
      expect(page.at_css("form[action='#{hmis_csv_importer_import_stop_path(running_import)}']")).to be_nil
    end

    context 'when the user can only view imports' do
      let(:role) { create(:role, can_view_imports: true) }

      it 'shows neither an enabled nor a disabled Stop button' do
        get import_path(running_import)

        expect(stop_link).to be_nil
        expect(page.at_css('button[disabled]')).to be_nil
        expect(page.text).not_to include(HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE)
      end
    end

    it 'refuses a request that arrives after the status flips while the job row is being locked' do
      importer_log.update!(status: 'cleaning')
      flipped = false
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
        next if flipped || !payload[:sql].include?('FOR UPDATE') || !payload[:sql].include?('delayed_jobs')

        flipped = true
        HmisCsvImporter::Importer::ImporterLog.where(id: importer_log.id).update_all(status: 'importing')
      end

      begin
        put hmis_csv_importer_import_stop_path(running_import)
      ensure
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end

      expect(flipped).to be(true)
      expect(response).to redirect_to(import_path(running_import))
      expect(flash[:alert]).to eq(HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE)
      expect(running_row.reload.cancellation_requested_at).to be_nil
    end

    it 'refuses the request without requesting a stop' do
      put hmis_csv_importer_import_stop_path(running_import)

      expect(response).to redirect_to(import_path(running_import))
      expect(flash[:alert]).to eq(HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE)
      expect(running_row.reload.cancellation_requested_at).to be_nil
    end
  end

  it 'returns not found for an import in a data source the user cannot view' do
    running_import.update!(data_source: other_data_source)

    put hmis_csv_importer_import_stop_path(running_import)

    expect(response).to have_http_status(:not_found)
    expect(running_row.reload.cancellation_requested_at).to be_nil
  end

  # authorize_with false -> not_authorized! -> NotAuthorizedError -> redirect to the user's root path with an alert
  context 'when the user can view imports but not upload HUD zips' do
    let(:role) { create(:role, can_view_imports: true) }

    it 'hides the button and redirects away without stopping the import' do
      get import_path(running_import)
      expect(stop_link).to be_nil

      put hmis_csv_importer_import_stop_path(running_import)
      expect(response).to redirect_to(user.my_root_path)
      expect(running_row.reload.cancellation_requested_at).to be_nil
    end
  end

  context 'when the user can upload HUD zips only for another data source' do
    let(:role) { create(:role, can_view_imports: true) }

    before do
      upload_collection = create(:collection)
      upload_collection.set_viewables({ data_sources: [other_data_source.id] })
      setup_access_control(user, create(:role, can_upload_hud_zips: true), upload_collection)
    end

    it 'hides the button and redirects away without stopping the import' do
      get import_path(running_import)
      expect(stop_link).to be_nil

      put hmis_csv_importer_import_stop_path(running_import)
      expect(response).to redirect_to(user.my_root_path)
      expect(running_row.reload.cancellation_requested_at).to be_nil
    end
  end
end
