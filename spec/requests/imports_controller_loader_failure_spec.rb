###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ImportsController, type: :request do
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:admin_role, can_view_imports: true) }
  let!(:collection) { create(:collection) }
  let(:message) { "Import stopped: SourceID 'MA-999' in Export.csv does not match SourceID 'MA-500' on the data source. No data was loaded." }

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  def create_import_log(status:, import_errors: nil, source: data_source, created_at: Time.current)
    loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: source.id, status: status, summary: {})
    HmisCsvImporter::ImportLog.create!(
      data_source: source,
      loader_log: loader_log,
      completed_at: Time.current,
      created_at: created_at,
      import_errors: import_errors,
    )
  end

  def alerts
    Nokogiri::HTML(response.body).css('.alert-danger')
  end

  describe 'GET show' do
    it 'shows the failure message once in an alert' do
      import_log = create_import_log(status: :failed, import_errors: [{ 'message' => message }])

      get import_path(import_log)

      expect(alerts.map { |node| node.text.squish }).to contain_exactly("Import failed. #{message}")
      expect(Nokogiri::HTML(response.body).text.scan(message).size).to eq(1)
    end

    it 'shows a generic failure when an older failed import has no message' do
      import_log = create_import_log(status: :failed, import_errors: nil)

      get import_path(import_log)

      expect(alerts.map { |node| node.text.squish }).to contain_exactly(
        'Import failed. The import failed before any data reached the warehouse.',
      )
    end

    it 'escapes markup in the message' do
      import_log = create_import_log(status: :failed, import_errors: [{ 'message' => '<script>alert(1)</script>' }])

      get import_path(import_log)

      expect(response.body).to include('&lt;script&gt;alert(1)&lt;/script&gt;')
      expect(response.body).not_to include('<script>alert(1)</script>')
    end

    it 'does not show the alert for a loaded import' do
      import_log = create_import_log(status: :loaded)

      get import_path(import_log)

      expect(response).to have_http_status(:ok)
      expect(alerts).to be_empty
    end

    it 'does not show the message to a user who cannot view the import data source' do
      other_data_source = create(:grda_warehouse_data_source)
      import_log = create_import_log(status: :failed, import_errors: [{ 'message' => message }], source: other_data_source)

      get import_path(import_log)

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include(message)
    end
  end

  describe 'GET index' do
    it 'reports failed instead of a duration for a failed import' do
      create_import_log(status: :failed, import_errors: [{ 'message' => message }], created_at: 10.minutes.ago)

      get imports_path

      expect(Nokogiri::HTML(response.body).at_css('tbody tr td:nth-child(3)').text.squish).to eq('failed')
    end

    it 'reports a duration for a loaded import' do
      create_import_log(status: :loaded, created_at: 10.minutes.ago)

      get imports_path

      expect(Nokogiri::HTML(response.body).at_css('tbody tr td:nth-child(3)').text.squish).to match(/10 minutes/)
    end

    it 'reports an import paused for review' do
      import_log = create_import_log(status: :loaded, created_at: 10.minutes.ago)
      importer_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source: data_source, status: :paused, summary: {})
      import_log.update!(importer_log: importer_log)

      get imports_path

      expect(Nokogiri::HTML(response.body).at_css('tbody tr td:nth-child(3)').text.squish).to eq('Paused for review')
    end

    it 'lists an import log whose type column names an unknown class' do
      import_log = create_import_log(status: :loaded)
      import_log.update_column(:type, 'Missing::ImportLog')

      get imports_path

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).css('tbody tr').size).to eq(1)
    end
  end
end
