###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'roo'

RSpec.describe 'Import detail pages for FY2020, FY2022 and FY2024 imports', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:admin_role, can_view_imports: true) }
  let!(:data_source) { create(:source_data_source) }

  let(:legacy_validation_types) do
    [
      'HmisCsvValidation::EntryAfterExit',
      'HmisCsvValidation::InclusionInSet',
      'HmisCsvValidation::NonBlankValidation',
      'HmisCsvValidation::OneHeadOfHousehold',
      'HmisCsvValidation::ValidFormat',
    ]
  end
  let(:legacy_error_types) do
    [
      'HmisCsvValidation::Length',
      'HmisCsvValidation::NonBlank',
      'HmisCsvValidation::UniqueHudKey',
    ]
  end

  before do
    setup_access_control(user, role, Collection.system_collection(:data_sources))
    sign_in(user)
  end

  def validation_filter(type, column)
    { filters: { validation: [type, column].to_s } }
  end

  def legacy_status(type, label)
    "LEGACY-#{type.demodulize}-#{label}"
  end

  # Logs are written through the HmisCsvImporter models; the FY2020 log models share these tables.
  def seed_import(log_type:, data_lake_module:, label:, stored_version: nil)
    loader_class = "#{data_lake_module}::Loader::Client".constantize
    importer_class = "#{data_lake_module}::Importer::Client".constantize
    personal_id = "PID-#{label}"

    upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current)
    loader_log = HmisCsvImporter::Loader::LoaderLog.create!(
      data_source_id: data_source.id,
      upload_id: upload.id,
      status: 'loaded',
      version: stored_version,
      started_at: 2.hours.ago,
      completed_at: 90.minutes.ago,
      summary: { 'Client.csv' => { 'total_lines' => 1, 'lines_loaded' => 1, 'total_errors' => 1, 'total_discarded' => 1 } },
    )
    importer_log = HmisCsvImporter::Importer::ImporterLog.create!(
      data_source_id: data_source.id,
      upload_id: upload.id,
      status: 'completed',
      version: stored_version,
      started_at: 80.minutes.ago,
      completed_at: 70.minutes.ago,
      summary: { 'Client.csv' => { 'pre_processed' => 1, 'added' => 1, 'removed' => 0, 'updated' => 0, 'unchanged' => 0, 'total_flags' => 2, 'total_errors' => 1 } },
    )
    import_log = GrdaWarehouse::ImportLog.create!(
      type: log_type,
      data_source: data_source,
      upload_id: upload.id,
      loader_log_id: loader_log.id,
      importer_log_id: importer_log.id,
      files: [[loader_class.name, 'Client.csv']],
      summary: {},
      completed_at: 1.hour.ago,
    )

    loaded_client = loader_class.create!(
      PersonalID: personal_id,
      data_source_id: data_source.id,
      loader_id: loader_log.id,
      loaded_at: 90.minutes.ago,
    )
    importer_class.create!(
      PersonalID: personal_id,
      data_source_id: data_source.id,
      importer_log_id: importer_log.id,
      pre_processed_at: 75.minutes.ago,
      source_id: loaded_client.id,
      source_type: loader_class.name,
    )

    loader_log.load_errors.create!(file_name: 'Client.csv', message: 'Error in Client.csv', details: "LOAD-ERROR-#{label}", source: 'bad,row')
    loader_log.row_processing_notes.create!(file_name: 'Client.csv', reason: "DISCARDED-#{label}", row: 'discarded,row')
    HmisCsvImporter::Importer::ImportError.create!(
      importer_log_id: importer_log.id,
      source_type: loader_class.name,
      source_id: loaded_client.id,
      message: 'Import failure',
      details: "IMPORT-ERROR-#{label}",
    )

    source = { importer_log_id: importer_log.id, source_type: loader_class.name, source_id: loaded_client.id }
    HmisCsvImporter::HmisCsvValidation::InclusionInSet.create!(**source, status: "VALIDATION-#{label}", validated_column: 'VeteranStatus')
    HmisCsvImporter::HmisCsvValidation::NonBlank.create!(**source, status: "VALIDATION-ERROR-#{label}", validated_column: 'FirstName')
    # Typed by string so the rows exist even if the legacy classes change shape.
    HmisCsvImporter::HmisCsvValidation::Base.insert_all!(
      (legacy_validation_types + legacy_error_types).map do |type|
        source.merge(type: type, status: legacy_status(type, label), validated_column: 'PersonalID')
      end,
    )

    { import_log: import_log, loader_log: loader_log, importer_log: importer_log, personal_id: personal_id }
  end

  def xlsx_rows(body)
    Tempfile.create(['download', '.xlsx']) do |file|
      file.binmode
      file.write(body)
      file.flush
      workbook = Roo::Excelx.new(file.path)
      workbook.sheets.to_h do |name|
        sheet = workbook.sheet(name)
        rows = sheet.first_row ? (sheet.first_row..sheet.last_row).map { |i| sheet.row(i) } : []
        [name, rows]
      end
    end
  end

  shared_examples 'HmisCsvImporter detail pages' do |version:, stored_version:|
    let(:label) { "#{version}-#{stored_version || 'inferred'}" }
    let!(:seeded) do
      seed_import(
        log_type: 'HmisCsvImporter::ImportLog',
        data_lake_module: HmisCsvImporter::Loader::LoaderLog.data_lake_module(version),
        label: label,
        stored_version: stored_version,
      )
    end
    let(:loader_log) { seeded[:loader_log] }
    let(:importer_log) { seeded[:importer_log] }
    let(:importer_validation_type) { 'HmisCsvImporter::HmisCsvValidation::InclusionInSet' }
    let(:importer_error_type) { 'HmisCsvImporter::HmisCsvValidation::NonBlank' }
    let(:fy2022_pending_reason) do
      'FY2022 Importer rows read the FY2026 column list and FY2022 Loader rows return no values'
    end

    it 'shows the import log with a link to every detail page' do
      get import_path(seeded[:import_log])

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(
        hmis_csv_importer_loaded_path(loader_log, file: 'Client.csv'),
        hmis_csv_importer_loader_error_path(loader_log, file: 'Client.csv'),
        hmis_csv_importer_row_processing_note_path(loader_log, file: 'Client.csv'),
        hmis_csv_importer_imported_path(importer_log, file: 'Client.csv'),
        hmis_csv_importer_importer_validation_path(importer_log, file: 'Client'),
        hmis_csv_importer_importer_validation_error_path(importer_log, file: 'Client'),
        hmis_csv_importer_importer_error_path(importer_log, file: 'Client'),
        hmis_csv_importer_importer_errors_path(importer_log, format: :xlsx),
      )
    end

    it 'shows the loaded Client row' do
      pending(fy2022_pending_reason) if version == '2022'

      get hmis_csv_importer_loaded_path(loader_log, file: 'Client.csv')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(seeded[:personal_id])
    end

    it 'shows the imported Client row' do
      pending(fy2022_pending_reason) if version == '2022'

      get hmis_csv_importer_imported_path(importer_log, file: 'Client.csv')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(seeded[:personal_id])
    end

    it 'shows the load error' do
      get hmis_csv_importer_loader_error_path(loader_log, file: 'Client.csv')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("LOAD-ERROR-#{label}")
    end

    it 'shows the row processing note' do
      get hmis_csv_importer_row_processing_note_path(loader_log, file: 'Client.csv')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("DISCARDED-#{label}")
    end

    it 'shows the import error with the PersonalID of its source row' do
      get hmis_csv_importer_importer_error_path(importer_log, file: 'Client')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("IMPORT-ERROR-#{label}", seeded[:personal_id])
    end

    it 'shows the selected HmisCsvImporter validation flag with its source row' do
      pending(fy2022_pending_reason) if version == '2022'

      get hmis_csv_importer_importer_validation_path(importer_log, file: 'Client'), params: validation_filter(importer_validation_type, 'VeteranStatus')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("VALIDATION-#{label}", seeded[:personal_id])
    end

    it 'shows the selected HmisCsvImporter validation error with its source row' do
      pending(fy2022_pending_reason) if version == '2022'

      get hmis_csv_importer_importer_validation_error_path(importer_log, file: 'Client'), params: validation_filter(importer_error_type, 'FirstName')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("VALIDATION-ERROR-#{label}", seeded[:personal_id])
    end

    it 'hides HmisCsvValidation-typed rows from the validation page even when one is requested' do
      legacy_validation_types.each do |type|
        get hmis_csv_importer_importer_validation_path(importer_log, file: 'Client'), params: validation_filter(type, 'PersonalID')

        expect(response).to have_http_status(:ok), type
        expect(response.body).not_to include('LEGACY-'), type
      end
    end

    it 'hides HmisCsvValidation-typed rows from the validation error page even when one is requested' do
      legacy_error_types.each do |type|
        get hmis_csv_importer_importer_validation_error_path(importer_log, file: 'Client'), params: validation_filter(type, 'PersonalID')

        expect(response).to have_http_status(:ok), type
        expect(response.body).not_to include('LEGACY-'), type
      end
    end

    it 'downloads the validation flags for one file without HmisCsvValidation-typed rows' do
      pending(fy2022_pending_reason) if version == '2022'

      get hmis_csv_importer_importer_validation_download_path(importer_log, 'Client')

      expect(response).to have_http_status(:ok)
      cells = xlsx_rows(response.body).values.flatten
      expect(cells).to include("VALIDATION-#{label}", seeded[:personal_id])
      expect(cells.grep(/LEGACY-/)).to eq([])
    end

    it 'downloads the error report, skipping HmisCsvValidation-typed rows' do
      get hmis_csv_importer_importer_errors_path(importer_log, format: :xlsx)

      expect(response).to have_http_status(:ok)
      cells = xlsx_rows(response.body).values.flatten
      expect(cells).to include("VALIDATION-#{label}", "VALIDATION-ERROR-#{label}", "IMPORT-ERROR-#{label}")
      expect(cells.grep(/LEGACY-/)).to eq([])
    end

    it 'leaves rows from another import of the same data source off every detail page' do
      pending(fy2022_pending_reason) if version == '2022'

      other = seed_import(
        log_type: 'HmisCsvImporter::ImportLog',
        data_lake_module: HmisCsvImporter::Loader::LoaderLog.data_lake_module(version),
        label: "other-#{label}",
        stored_version: stored_version,
      )
      pages = {
        loaded: [hmis_csv_importer_loaded_path(loader_log, file: 'Client.csv'), {}],
        imported: [hmis_csv_importer_imported_path(importer_log, file: 'Client.csv'), {}],
        importer_error: [hmis_csv_importer_importer_error_path(importer_log, file: 'Client'), {}],
        importer_validation: [hmis_csv_importer_importer_validation_path(importer_log, file: 'Client'), validation_filter(importer_validation_type, 'VeteranStatus')],
        importer_validation_error: [hmis_csv_importer_importer_validation_error_path(importer_log, file: 'Client'), validation_filter(importer_error_type, 'FirstName')],
      }

      pages.each do |page, (path, params)|
        get path, params: params

        expect(response).to have_http_status(:ok), page.to_s
        expect(response.body).to include(seeded[:personal_id]), page.to_s
        expect(response.body).not_to include(other[:personal_id]), page.to_s
      end
    end
  end

  # Before FY2026 the version was not stored on the logs; the pages infer it from ImportLog#files.
  ['2020', '2022', '2024'].each do |version|
    describe "an FY#{version} import with no stored version" do
      include_examples 'HmisCsvImporter detail pages', version: version, stored_version: nil
    end
  end

  describe 'an FY2024 import with the version stored on its logs' do
    include_examples 'HmisCsvImporter detail pages', version: '2024', stored_version: '2024'
  end

  describe 'an FY2020 import logged as HmisCsvTwentyTwenty::ImportLog' do
    let!(:seeded) do
      seed_import(log_type: 'HmisCsvTwentyTwenty::ImportLog', data_lake_module: 'HmisCsvTwentyTwenty', label: 'fy2020-driver')
    end
    let(:loader_log) { seeded[:loader_log] }
    let(:importer_log) { seeded[:importer_log] }

    it 'shows the import log with links to the FY2020 detail pages' do
      get import_path(seeded[:import_log])

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(
        hmis_csv_twenty_twenty_loaded_path(loader_log, file: 'Client.csv'),
        hmis_csv_twenty_twenty_loader_error_path(loader_log, file: 'Client.csv'),
        hmis_csv_twenty_twenty_imported_path(importer_log, file: 'Client.csv'),
        hmis_csv_twenty_twenty_importer_validation_path(importer_log, file: 'Client'),
        hmis_csv_twenty_twenty_importer_error_path(importer_log, file: 'Client'),
      )
    end

    it 'shows the loaded and imported Client rows' do
      get hmis_csv_twenty_twenty_loaded_path(loader_log, file: 'Client.csv')
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(seeded[:personal_id])

      get hmis_csv_twenty_twenty_imported_path(importer_log, file: 'Client.csv')
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(seeded[:personal_id])
    end

    it 'shows the load error and the import error' do
      get hmis_csv_twenty_twenty_loader_error_path(loader_log, file: 'Client.csv')
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('LOAD-ERROR-fy2020-driver')

      get hmis_csv_twenty_twenty_importer_error_path(importer_log, file: 'Client')
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('IMPORT-ERROR-fy2020-driver', seeded[:personal_id])
    end

    it 'shows each HmisCsvValidation validation type with its FY2020 Loader source row' do
      legacy_validation_types.each do |type|
        get hmis_csv_twenty_twenty_importer_validation_path(importer_log, file: 'Client'), params: validation_filter(type, 'PersonalID')

        expect(response).to have_http_status(:ok), type
        expect(response.body).to include(legacy_status(type, 'fy2020-driver'), seeded[:personal_id])
      end
    end

    it 'shows each HmisCsvValidation error type with its FY2020 Loader source row' do
      legacy_error_types.each do |type|
        get hmis_csv_twenty_twenty_importer_validation_error_path(importer_log, file: 'Client'), params: validation_filter(type, 'PersonalID')

        expect(response).to have_http_status(:ok), type
        expect(response.body).to include(legacy_status(type, 'fy2020-driver'), seeded[:personal_id])
      end
    end

    it 'hides HmisCsvImporter-typed rows on the FY2020 validation page even when one is requested' do
      get hmis_csv_twenty_twenty_importer_validation_path(importer_log, file: 'Client'),
          params: validation_filter('HmisCsvImporter::HmisCsvValidation::InclusionInSet', 'VeteranStatus')

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('VALIDATION-fy2020-driver')
    end

    it 'hides HmisCsvImporter-typed rows on the FY2020 validation error page even when one is requested' do
      get hmis_csv_twenty_twenty_importer_validation_error_path(importer_log, file: 'Client'),
          params: validation_filter('HmisCsvImporter::HmisCsvValidation::NonBlank', 'FirstName')

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('VALIDATION-ERROR-fy2020-driver')
    end

    it 'downloads every HmisCsvValidation validation row for the file' do
      get hmis_csv_twenty_twenty_importer_validation_download_path(importer_log, 'Client')

      expect(response).to have_http_status(:ok)
      sheet_rows = xlsx_rows(response.body).values.flatten(1)
      header = sheet_rows.first
      status_index = header.index('Message')
      statuses = sheet_rows.drop(1).map { |row| row[status_index] }
      expect(statuses).to include(*legacy_validation_types.map { |type| legacy_status(type, 'fy2020-driver') })
      expect(statuses).not_to include('VALIDATION-fy2020-driver')
      expect(sheet_rows.flatten).to include(seeded[:personal_id])
    end

    it 'leaves rows from another FY2020 import of the same data source off every detail page' do
      other = seed_import(log_type: 'HmisCsvTwentyTwenty::ImportLog', data_lake_module: 'HmisCsvTwentyTwenty', label: 'other-fy2020-driver')
      legacy_type = legacy_validation_types.first
      legacy_error_type = legacy_error_types.first
      pages = {
        loaded: [hmis_csv_twenty_twenty_loaded_path(loader_log, file: 'Client.csv'), {}],
        imported: [hmis_csv_twenty_twenty_imported_path(importer_log, file: 'Client.csv'), {}],
        importer_error: [hmis_csv_twenty_twenty_importer_error_path(importer_log, file: 'Client'), {}],
        importer_validation: [hmis_csv_twenty_twenty_importer_validation_path(importer_log, file: 'Client'), validation_filter(legacy_type, 'PersonalID')],
        importer_validation_error: [hmis_csv_twenty_twenty_importer_validation_error_path(importer_log, file: 'Client'), validation_filter(legacy_error_type, 'PersonalID')],
      }

      pages.each do |page, (path, params)|
        get path, params: params

        expect(response).to have_http_status(:ok), page.to_s
        expect(response.body).to include(seeded[:personal_id]), page.to_s
        expect(response.body).not_to include(other[:personal_id]), page.to_s
      end
    end
  end

  describe 'detail pages and downloads requested by a user without access to the import data source' do
    let!(:other_data_source) { create(:source_data_source) }
    let!(:outsider) { create(:acl_user) }

    before do
      other_collection = create(:collection)
      other_collection.set_viewables({ data_sources: [other_data_source.id] })
      setup_access_control(outsider, role, other_collection)
      sign_out(user)
      sign_in(outsider)
    end

    {
      'HmisCsvImporter::ImportLog' => 'HmisCsvTwentyTwentyFour',
      'HmisCsvTwentyTwenty::ImportLog' => 'HmisCsvTwentyTwenty',
    }.each do |log_type, data_lake_module|
      context "with an #{log_type}" do
        let!(:seeded) { seed_import(log_type: log_type, data_lake_module: data_lake_module, label: 'scoped') }
        let(:loader_log) { seeded[:loader_log] }
        let(:importer_log) { seeded[:importer_log] }

        it 'responds not found to every detail page and shows no rows' do
          paths = if log_type.start_with?('HmisCsvTwentyTwenty')
            {
              loaded: hmis_csv_twenty_twenty_loaded_path(loader_log, file: 'Client.csv'),
              loader_error: hmis_csv_twenty_twenty_loader_error_path(loader_log, file: 'Client.csv'),
              imported: hmis_csv_twenty_twenty_imported_path(importer_log, file: 'Client.csv'),
              importer_validation: hmis_csv_twenty_twenty_importer_validation_path(importer_log, file: 'Client'),
              importer_validation_error: hmis_csv_twenty_twenty_importer_validation_error_path(importer_log, file: 'Client'),
              importer_error: hmis_csv_twenty_twenty_importer_error_path(importer_log, file: 'Client'),
            }
          else
            {
              loaded: hmis_csv_importer_loaded_path(loader_log, file: 'Client.csv'),
              imported: hmis_csv_importer_imported_path(importer_log, file: 'Client.csv'),
              importer_validation: hmis_csv_importer_importer_validation_path(importer_log, file: 'Client'),
              importer_validation_error: hmis_csv_importer_importer_validation_error_path(importer_log, file: 'Client'),
              importer_error: hmis_csv_importer_importer_error_path(importer_log, file: 'Client'),
            }
          end

          paths.each do |page, path|
            # A not-found response does not persist the session, so each request signs in again.
            sign_in(outsider)
            get path

            expect(response).to have_http_status(:not_found), "#{page} responded #{response.status}"
            expect(response.body).not_to include(seeded[:personal_id]), page.to_s
          end
        end

        it 'responds not found to the validation download and sends no rows' do
          path = if log_type.start_with?('HmisCsvTwentyTwenty')
            hmis_csv_twenty_twenty_importer_validation_download_path(importer_log, 'Client')
          else
            hmis_csv_importer_importer_validation_download_path(importer_log, 'Client')
          end

          get path

          expect(response).to have_http_status(:not_found)
          expect(response.body).not_to include(seeded[:personal_id])
        end
      end
    end

    context 'with an HmisCsvImporter::ImportLog' do
      let(:label) { 'scoped' }
      let!(:seeded) { seed_import(log_type: 'HmisCsvImporter::ImportLog', data_lake_module: 'HmisCsvTwentyTwentyFour', label: label) }
      # Built from the label so the exception page's source excerpt cannot contain them.
      let(:seeded_values) { ["IMPORT-ERROR-#{label}", "VALIDATION-#{label}", seeded[:personal_id]] }

      it 'responds not found to the error report download and sends no rows' do
        get hmis_csv_importer_importer_errors_path(seeded[:importer_log], format: :xlsx)

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(*seeded_values)
      end

      it 'still serves the error report to a user with access to the data source' do
        sign_out(outsider)
        sign_in(user)

        get hmis_csv_importer_importer_errors_path(seeded[:importer_log], format: :xlsx)

        expect(response).to have_http_status(:ok)
        expect(xlsx_rows(response.body).values.flatten).to include(*seeded_values)
      end
    end
  end

  describe 'source data for a record with staging rows from one retired year' do
    def seed_staging_rows(data_lake_module, client, year)
      upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current)
      loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: 'loaded')
      importer_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: 'completed')
      loaded = "#{data_lake_module}::Loader::Client".constantize.create!(
        PersonalID: client.PersonalID,
        data_source_id: data_source.id,
        ExportID: "LOADED-FY#{year}",
        loader_id: loader_log.id,
        loaded_at: Time.current,
      )
      "#{data_lake_module}::Importer::Client".constantize.create!(
        PersonalID: client.PersonalID,
        data_source_id: data_source.id,
        ExportID: "IMPORTED-FY#{year}",
        importer_log_id: importer_log.id,
        pre_processed_at: Time.current,
        source_id: loaded.id,
        source_type: loaded.class.name,
      )
    end

    let!(:fy2020_client) { create(:grda_warehouse_hud_client, data_source: data_source, ExportID: 'WAREHOUSE') }
    let!(:fy2024_client) { create(:grda_warehouse_hud_client, data_source: data_source, ExportID: 'WAREHOUSE') }

    before do
      seed_staging_rows('HmisCsvTwentyTwenty', fy2020_client, 2020)
      seed_staging_rows('HmisCsvTwentyTwentyFour', fy2024_client, 2024)
    end

    it 'shows the FY2020 loaded and imported values under FY2020 headers' do
      get source_datum_path(id: fy2020_client.id, type: 'Client')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('LOADED-FY2020', 'IMPORTED-FY2020', '<th>Ethnicity</th>')
      expect(response.body).not_to include('<th>HispanicLatinaeo</th>')
      expect(response.body).not_to include('LOADED-FY2024')
    end

    it 'shows the FY2024 loaded and imported values under FY2024 headers' do
      get source_datum_path(id: fy2024_client.id, type: 'Client')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('LOADED-FY2024', 'IMPORTED-FY2024', '<th>HispanicLatinaeo</th>')
      expect(response.body).not_to include('<th>Ethnicity</th>')
      expect(response.body).not_to include('LOADED-FY2020')
    end
  end

  # Detail pages render rows through hmis_data and key the link column on hud_key.
  ['2020', '2022', '2024'].each do |version|
    describe "FY#{version} staging classes" do
      let(:fy2022_importers_reading_fy2026_columns) do
        ['Export', 'Project', 'Client', 'Enrollment', 'EnrollmentCoc', 'Exit', 'HealthAndDv', 'IncomeBenefit', 'Service', 'CurrentLivingSituation']
      end
      let!(:loader_log) { HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: 'loaded') }
      let!(:importer_log) { HmisCsvImporter::Importer::ImporterLog.create!(data_source_id: data_source.id, status: 'completed') }

      {
        'Loader' => :loadable_files,
        'Importer' => :importable_files,
      }.each do |phase, files_method|
        HmisCsvImporter::Loader::LoaderLog.data_lake_module(version).public_send(files_method).each_value do |klass|
          it "reads a seeded #{klass.name} row back through hmis_data" do
            broken_in_fy2022 = phase == 'Loader' || fy2022_importers_reading_fy2026_columns.include?(klass.name.demodulize)
            pending('FY2022 Loader classes return no values and these FY2022 Importer classes read the FY2026 column list') if version == '2022' && broken_in_fy2022

            structure_keys = klass.hmis_structure(version: version).keys
            expect(klass.table_exists?).to be(true)
            expect(structure_keys).not_to be_empty
            expect(structure_keys).to include(klass.hud_key)

            key_value = "KEY-#{klass.name}"
            required = if phase == 'Loader'
              { loader_id: loader_log.id, loaded_at: Time.current }
            else
              { importer_log_id: importer_log.id, pre_processed_at: Time.current, source_id: 0, source_type: klass.name }
            end
            row = klass.create!(klass.hud_key => key_value, data_source_id: data_source.id, **required)

            expect(row.hmis_data[klass.hud_key]).to eq(key_value)
          end
        end
      end
    end
  end
end
