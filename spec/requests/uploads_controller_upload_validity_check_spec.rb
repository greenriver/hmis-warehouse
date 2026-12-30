###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UploadsController, type: :request do
  let(:data_source) { create(:source_data_source, short_name: 'HV', source_id: 'MA-500') }
  let(:role) { create(:role, name: 'uploader', can_upload_hud_zips: true, can_view_projects: true) }
  let(:collection) { create(:collection) }
  let(:user) { create(:acl_user) }
  def tmp_dir
    @tmp_dir ||= Dir.mktmpdir('uploads-validity-check')
  end

  let(:enqueued_job) { instance_double(Importing::HudZip::HmisAutoMigrateJob, provider_job_id: 42) }

  # Real access control rather than a stubbed scope, so removing the data source
  # scoping from set_data_source fails these instead of going unnoticed.
  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  after(:each) { FileUtils.remove_entry(@tmp_dir) if @tmp_dir && File.exist?(@tmp_dir) }

  def export_csv(source_id: 'MA-500')
    <<~CSV
      ExportID,SourceType,SourceID,SourceName,ExportStartDate,ExportEndDate
      EX-1,3,#{source_id},Example Vendor,2026-01-01,2026-06-30
    CSV
  end

  def zip_upload(contents: export_csv, name: 'export.zip', entry: 'Export.csv')
    path = File.join(tmp_dir, name)
    Zip::File.open(path, create: true) do |zip|
      zip.get_output_stream(entry) { |f| f.write(contents) }
    end
    Rack::Test::UploadedFile.new(path, 'application/zip')
  end

  def post_create(file:)
    post data_source_uploads_path(data_source), params: {
      grda_warehouse_upload: { hmis_zip: file, dry_run: '0' },
    }
  end

  describe 'authorization' do
    it 'refuses a user without can_upload_hud_zips' do
      unprivileged = create(:acl_user)
      setup_access_control(unprivileged, create(:role, name: 'viewer', can_view_projects: true), collection)
      sign_in unprivileged

      expect { post_create(file: zip_upload) }.not_to change(GrdaWarehouse::Upload, :count)

      expect(response).not_to have_http_status(:ok)
    end

    it 'refuses a user with the permission but no grant on this data source' do
      ungranted = create(:acl_user)
      setup_access_control(ungranted, role, create(:collection))
      sign_in ungranted

      expect { post_create(file: zip_upload) }.not_to change(GrdaWarehouse::Upload, :count)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST create' do
    # A matching SourceID is itself evidence the file belongs here, so nothing else
    # is asked for.
    it 'queues a matching SourceID without asking the user to name the data source' do
      allow(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).and_return(enqueued_job)

      expect { post_create(file: zip_upload) }.to change(GrdaWarehouse::Upload, :count).by(1)

      expect(response).to redirect_to(action: :index)
      expect(GrdaWarehouse::Upload.order(:id).last.export_source_check['typed_short_name']).to be_nil
    end

    it 'enqueues when the SourceID matches' do
      expect(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).
        with(hash_including(source_id_override: false)).and_return(enqueued_job)

      expect { post_create(file: zip_upload) }.to change(GrdaWarehouse::Upload, :count).by(1)

      expect(response).to redirect_to(action: :index)
      expect(GrdaWarehouse::Upload.order(:id).last.delayed_job_id).to eq(42)
    end

    it 'holds a mismatched SourceID for confirmation' do
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/Observed SourceID.*?<td>\s*MA-999\s*<\/td>/m)
      expect(response.body).to match(/Expected SourceID.*?<td>\s*MA-500\s*<\/td>/m)
      expect(GrdaWarehouse::Upload.order(:id).last.delayed_job_id).to be_nil
    end

    it 'holds a blank SourceID for confirmation' do
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post_create(file: zip_upload(contents: export_csv(source_id: '')))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Confirm and Import')
    end

    it 'holds an unreadable archive for confirmation' do
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)
      path = File.join(tmp_dir, 'export.7z')
      File.binwrite(path, 'not readable here')

      post_create(file: Rack::Test::UploadedFile.new(path, 'application/x-7z-compressed'))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('SourceID could not be read from this file')
    end

    # The check runs before the attachment is stored, so a rejected archive never
    # reaches storage at all.
    it 'does not create an Upload when the zip is malformed' do
      path = File.join(tmp_dir, 'broken.zip')
      File.binwrite(path, 'this is not a zip file')

      expect { post_create(file: Rack::Test::UploadedFile.new(path, 'application/zip')) }.
        to not_change(GrdaWarehouse::Upload, :count).
        and not_change(ActiveStorage::Blob, :count)

      expect(response.body).to include('could not be read as a zip archive')
    end

    it 'refuses when imports are disabled for the data source' do
      data_source.update!(disable_imports: true)

      expect do
        post_create(file: zip_upload)
      end.not_to change(GrdaWarehouse::Upload, :count)

      expect(response).to redirect_to(data_source_uploads_path(data_source))
    end

    # dry_run is not a column on uploads, so the checkbox on the confirmation form is
    # the only thing carrying it across the two phases.
    it 'carries dry_run into the confirmation form' do
      post data_source_uploads_path(data_source), params: {
        grda_warehouse_upload: {
          hmis_zip: zip_upload(contents: export_csv(source_id: 'MA-999')),
          dry_run: '1',
        },
      }

      expect(Nokogiri::HTML(response.body).at_css('input#dry_run')['checked']).to be_present
    end

    it 'does not create an Upload when Export.csv is missing' do
      file = zip_upload(contents: "PersonalID\n1\n", entry: 'Client.csv')

      expect { post_create(file: file) }.
        to not_change(GrdaWarehouse::Upload, :count).
        and not_change(ActiveStorage::Blob, :count)

      expect(response.body).to include('does not contain an Export.csv')
    end

    # #confirm acts on this row rather than on posted values or a second read.
    it 'records what the check observed when the upload is created' do
      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))

      check = GrdaWarehouse::Upload.order(:id).last.export_source_check
      expect(check['file_source_id']).to eq('MA-999')
      expect(check['file_source_name']).to eq('Example Vendor')
      expect(check['file_export_start_date']).to eq('2026-01-01')
      expect(check['data_source_source_id']).to eq('MA-500')
      expect(check['typed_short_name']).to be_nil
      expect(check['acknowledged_at']).to be_nil
    end

    # Pulling the archive back out of storage to read one member is what this avoids.
    it 'reads the archive once across upload and confirmation' do
      allow(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).and_return(enqueued_job)
      expect(HmisCsvImporter::UploadValidityCheck).to receive(:new).once.and_call_original

      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))
      created = GrdaWarehouse::Upload.order(:id).last
      post confirm_data_source_upload_path(data_source, created), params: { grda_warehouse_upload: { short_name_confirmation: 'HV' } }

      expect(response).to redirect_to(action: :index)
    end
  end

  describe 'POST confirm' do
    let!(:upload) do
      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))
      GrdaWarehouse::Upload.order(:id).last
    end

    def post_confirm(short_name: 'HV')
      post confirm_data_source_upload_path(data_source, upload), params: {
        grda_warehouse_upload: { short_name_confirmation: short_name, dry_run: '1' },
      }
    end

    it 'writes the audit record and enqueues with the override' do
      expect(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).
        with(hash_including(source_id_override: true, dry_run: true)).and_return(enqueued_job)

      post_confirm

      expect(response).to redirect_to(action: :index)
      upload.reload
      expect(upload.export_source_check['typed_short_name']).to eq('HV')
      expect(upload.export_source_check['data_source_source_id']).to eq('MA-500')
      expect(upload.export_source_check['file_source_id']).to eq('MA-999')
      expect(upload.export_source_check['file_source_name']).to eq('Example Vendor')
      expect(upload.export_source_check['check_error']).to be_nil
      expect(upload.export_source_check['acknowledged_by_user_id']).to eq(user.id)
      expect(upload.source_id_overridden?).to be true
      expect(upload.delayed_job_id).to eq(42)
    end

    # An unverifiable archive records no observed SourceID, but the Loader expands
    # the file and can compare it itself, so confirming must leave that check on.
    it 'does not override the check when confirming an unverifiable archive' do
      path = File.join(tmp_dir, 'unverifiable.7z')
      File.binwrite(path, 'not readable here')
      post_create(file: Rack::Test::UploadedFile.new(path, 'application/x-7z-compressed'))
      seven_zip = GrdaWarehouse::Upload.order(:id).last

      expect(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).
        with(hash_including(source_id_override: false)).and_return(enqueued_job)

      post confirm_data_source_upload_path(data_source, seven_zip), params: { grda_warehouse_upload: { short_name_confirmation: 'HV' } }

      expect(seven_zip.reload.export_source_check['file_source_id']).to be_nil
      expect(seven_zip.export_source_check['check_error']).to eq('unverifiable')
      expect(seven_zip.source_id_overridden?).to be false
    end

    # Re-posting would queue a second import of the same file; the job's advisory
    # lock serializes the two but runs both.
    it 'refuses a second confirmation of the same upload' do
      expect(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).
        once.and_return(enqueued_job)

      post_confirm
      post_confirm

      expect(response).to redirect_to(action: :index)
      expect(flash[:alert]).to include('no longer waiting for confirmation')
    end

    it 'refuses to confirm an upload that was queued without a confirmation' do
      allow(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).and_return(enqueued_job)
      post_create(file: zip_upload)
      matched = GrdaWarehouse::Upload.order(:id).last
      expect(matched.delayed_job_id).to eq(42)

      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post confirm_data_source_upload_path(data_source, matched), params: { grda_warehouse_upload: { short_name_confirmation: 'HV' } }

      expect(response).to redirect_to(action: :index)
      expect(matched.reload.export_source_check['acknowledged_at']).to be_nil
    end

    # Importers::HmisAutoMigrate::Base#upload creates records with no check, no job id
    # and nothing imported yet. Confirming one would act on an upload that was never
    # offered a confirmation, and there is no stored row to merge an acknowledgment into.
    it 'refuses to confirm an upload the automated importers created' do
      automated = create(:grda_warehouse_upload, data_source: data_source, user: user)
      expect(automated.export_source_check).to be_nil
      expect(automated.delayed_job_id).to be_nil
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post confirm_data_source_upload_path(data_source, automated), params: { grda_warehouse_upload: { short_name_confirmation: 'HV' } }

      expect(response).to redirect_to(action: :index)
      expect(flash[:alert]).to include('no longer waiting for confirmation')
      expect(automated.reload.export_source_check).to be_nil
    end

    it 'refuses a data source name that does not match' do
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post_confirm(short_name: 'WRONG')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('does not match this data source')
      expect(upload.reload.delayed_job_id).to be_nil
    end

    # An empty box would otherwise confirm a data source that has no short name.
    it 'refuses an empty data source name' do
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post_confirm(short_name: '')

      expect(response).to have_http_status(:ok)
      expect(upload.reload.delayed_job_id).to be_nil
    end

    it 'accepts the name case-insensitively and with surrounding whitespace' do
      expect(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).and_return(enqueued_job)

      post_confirm(short_name: ' hv ')

      expect(response).to redirect_to(action: :index)
      expect(upload.reload.export_source_check['typed_short_name']).to eq('hv')
    end

    it 'does not reach an upload belonging to another data source' do
      other = create(:source_data_source, short_name: 'OT')
      upload.update_column(:data_source_id, other.id)
      expect(Importing::HudZip::HmisAutoMigrateJob).not_to receive(:perform_later)

      post confirm_data_source_upload_path(data_source, upload), params: { grda_warehouse_upload: { short_name_confirmation: 'HV' } }

      expect(response).to have_http_status(:not_found)
      expect(upload.reload.export_source_check['acknowledged_at']).to be_nil
    end
  end

  # set_upload is shared, so scoping it for #confirm tightened these too
  describe 'upload lookup scoping' do
    let!(:other_upload) do
      other = create(:source_data_source, short_name: 'OT')
      create(:grda_warehouse_upload, data_source: other)
    end

    it 'does not show an upload belonging to another data source' do
      get data_source_upload_path(data_source, other_upload)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET show' do
    let!(:upload) do
      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))
      GrdaWarehouse::Upload.order(:id).last
    end

    it 'reopens the confirmation screen from the stored check, and confirming from it queues' do
      get data_source_upload_path(data_source, upload)

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/Observed SourceID.*?<td>\s*MA-999\s*<\/td>/m)

      expect(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).
        with(hash_including(upload_id: upload.id, dry_run: true, source_id_override: true)).and_return(enqueued_job)
      post confirm_data_source_upload_path(data_source, upload), params: {
        grda_warehouse_upload: { short_name_confirmation: 'HV', dry_run: '1' },
      }

      expect(response).to redirect_to(action: :index)
    end

    it 'sends an upload that was already queued back to the index' do
      upload.update!(delayed_job_id: 42)

      get data_source_upload_path(data_source, upload)

      expect(response).to redirect_to(action: :index)
    end
  end

  describe 'GET index' do
    # Cancelling or navigating away from the confirm screen leaves the
    # held upload in place; its row links back to the confirmation screen.
    it 'labels an unconfirmed upload and links to its confirmation screen' do
      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))
      upload = GrdaWarehouse::Upload.order(:id).last

      get data_source_uploads_path(data_source)

      row = Nokogiri::HTML(response.body).at_css('tbody tr')
      expect(row.at_css('.badge.text-bg-secondary').text).to eq('Not confirmed')
      expect(row.at_css('a', text: 'Review and confirm')['href']).to eq(data_source_upload_path(data_source, upload))
      expect(row.text).not_to include('processing...')
    end

    it 'shows a readable badge on an overridden upload' do
      allow(Importing::HudZip::HmisAutoMigrateJob).to receive(:perform_later).and_return(enqueued_job)
      post_create(file: zip_upload(contents: export_csv(source_id: 'MA-999')))
      upload = GrdaWarehouse::Upload.order(:id).last
      post confirm_data_source_upload_path(data_source, upload), params: {
        grda_warehouse_upload: { short_name_confirmation: 'HV', dry_run: '0' },
      }

      get data_source_uploads_path(data_source)

      expect(Nokogiri::HTML(response.body).at_css('tbody tr .badge.text-bg-warning').text).to eq('SourceID overridden')
    end

    it 'links a failed loader to its import log' do
      upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current)
      loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: :failed, summary: {})
      import_log = HmisCsvImporter::ImportLog.create!(data_source: data_source, upload: upload, loader_log: loader_log, completed_at: Time.current)

      get data_source_uploads_path(data_source)

      row = Nokogiri::HTML(response.body).at_css('tbody tr')
      expect(row.at_css('a', text: 'failed')['href']).to eq(import_path(id: import_log.id))
    end

    describe 'query count' do
      # A finished upload keeps its delayed_job_id after the job row is deleted,
      # so each row points at a job that no longer exists.
      def create_finished_upload(job_id:)
        upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current, delayed_job_id: job_id)
        loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: :loaded, summary: {})
        importer_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source: data_source, status: :completed, summary: {})
        HmisCsvImporter::ImportLog.create!(data_source: data_source, upload: upload, loader_log: loader_log, importer_log: importer_log, completed_at: Time.current)
      end

      def index_query_count
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name].in?(['SCHEMA', 'TRANSACTION']) || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get data_source_uploads_path(data_source) }
        count
      end

      it 'runs the same number of queries for three uploads as for one' do
        create_finished_upload(job_id: 999_001)
        get data_source_uploads_path(data_source) # warm per-request caches outside the count
        one_row = index_query_count

        create_finished_upload(job_id: 999_002)
        create_finished_upload(job_id: 999_003)
        three_rows = index_query_count

        expect(Nokogiri::HTML(response.body).css('tbody tr').size).to eq(3)
        expect(three_rows).to eq(one_row)
      end
    end
  end
end
