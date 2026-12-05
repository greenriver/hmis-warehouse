###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'roo'

RSpec.describe 'Head of household validation flags on FY2026 import reports', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:admin_role, can_view_imports: true) }
  let!(:data_source) { create(:source_data_source) }
  let(:enrollment_id) { 'ENR-HOH-BLANK-COC' }
  let(:files) { [['HmisCsvTwentyTwentySix::Loader::Enrollment', 'Enrollment.csv']] }

  let!(:importer_log) do
    upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current)
    loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: 'loaded', version: '2026', summary: {})
    importer_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: 'completed', version: '2026', summary: {})
    GrdaWarehouse::ImportLog.create!(
      type: 'HmisCsvImporter::ImportLog',
      data_source: data_source,
      upload_id: upload.id,
      loader_log_id: loader_log.id,
      importer_log_id: importer_log.id,
      files: files,
      summary: {},
      completed_at: 1.hour.ago,
    )
    loaded_enrollment = HmisCsvTwentyTwentySix::Loader::Enrollment.create!(
      EnrollmentID: enrollment_id,
      PersonalID: 'PID-HOH',
      RelationshipToHoH: 1,
      data_source_id: data_source.id,
      loader_id: loader_log.id,
      loaded_at: 90.minutes.ago,
    )
    row = {
      'EnrollmentCoC' => nil,
      'RelationshipToHoH' => 1,
      'importer_log_id' => importer_log.id,
      'source_id' => loaded_enrollment.id,
      'source_type' => loaded_enrollment.class.name,
    }
    HmisCsvImporter::HmisCsvValidation::NonBlankValidationHoh.check_validity!(row, :EnrollmentCoC).save!
    importer_log
  end

  before do
    setup_access_control(user, role, Collection.system_collection(:data_sources))
    sign_in(user)
  end

  def xlsx_cells(body)
    Tempfile.create(['download', '.xlsx']) do |file|
      file.binmode
      file.write(body)
      file.flush
      workbook = Roo::Excelx.new(file.path)
      workbook.sheets.flat_map do |name|
        sheet = workbook.sheet(name)
        sheet.first_row ? (sheet.first_row..sheet.last_row).flat_map { |i| sheet.row(i) } : []
      end
    end
  end

  it 'lists the flag in the error report download' do
    get hmis_csv_importer_importer_errors_path(importer_log, format: :xlsx)

    expect(response).to have_http_status(:ok)
    expect(xlsx_cells(response.body)).to include('A value is required for EnrollmentCoC', enrollment_id)
  end

  it 'lists the flag in the Enrollment validation download' do
    get hmis_csv_importer_importer_validation_download_path(importer_log, 'Enrollment')

    expect(response).to have_http_status(:ok)
    expect(xlsx_cells(response.body)).to include('A value is required for EnrollmentCoC', enrollment_id)
  end

  it 'shows the flag on the Enrollment validation page' do
    get hmis_csv_importer_importer_validation_path(importer_log, file: 'Enrollment')

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('A value is required for EnrollmentCoC', enrollment_id)
  end

  it 'counts the flag in the Enrollment validation total' do
    expect(importer_log.import_validations_count('Enrollment.csv', files)).to eq(1)
  end
end
