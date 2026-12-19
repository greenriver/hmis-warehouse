###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Import log page for a stopped import', type: :request do
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let(:role) { create(:role, can_view_imports: true) }
  let!(:collection) { create(:collection) }
  let(:banner) { 'Import stopped before it wrote to the warehouse. The warehouse is unchanged.' }

  def import_with_importer_status(status)
    importer_log = create(:hmis_csv_importer_log, data_source: data_source, status: status, started_at: 2.hours.ago, completed_at: 1.hour.ago)
    create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, completed_at: 30.minutes.ago, type: 'HmisCsvImporter::ImportLog')
  end

  def page_text = Nokogiri::HTML(response.body).text

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  it 'shows the stopped banner and no post-processing time' do
    get import_path(import_with_importer_status('cancelled'))

    expect(page_text).to include(banner)
    expect(page_text).to include('Ran before stopping')
    expect(page_text).not_to include('Post-Processing')
  end

  context 'when the import raises after the importer starts' do
    let(:fixture) { 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/enrollment_test_files' }
    let(:source_data_source) { create(:source_data_source) }

    before do
      allow_any_instance_of(HmisCsvImporter::Importer::Importer).to receive(:pre_process!).and_raise('boom') # rubocop:disable RSpec/AnyInstance
      collection.set_viewables({ data_sources: [source_data_source.id] })
      expect { import_hmis_csv_fixture(fixture, data_source: source_data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026') }.to raise_error('boom')
    end

    it 'shows no import time and no importer summary' do
      import_log = GrdaWarehouse::ImportLog.where(data_source_id: source_data_source.id).order(:id).last
      expect(import_log.completed_at).to be_nil

      get import_path(import_log)

      expect(response).to have_http_status(:ok)
      expect(page_text).to include('Loaded')
      expect(page_text).not_to match(/Imported\s+processing/)
      expect(page_text).not_to include('Importer Summary')
    end
  end

  it 'shows post-processing and no banner for a completed import' do
    get import_path(import_with_importer_status('complete'))

    expect(page_text).to include('Post-Processing')
    expect(page_text).not_to include(banner)
  end
end
