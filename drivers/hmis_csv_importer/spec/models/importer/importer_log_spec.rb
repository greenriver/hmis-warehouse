###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::Importer::ImporterLog, type: :model do
  describe '#superseded_by_later_import?' do
    let!(:data_source) { create(:grda_warehouse_data_source) }
    let!(:other_data_source) { create(:grda_warehouse_data_source) }
    let!(:earlier_complete_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'complete') }
    let!(:paused_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'paused', completed_at: nil) }

    it 'is false when only earlier imports, other data sources, and unfinished later imports exist' do
      create(:hmis_csv_importer_log, data_source: other_data_source, status: 'complete')
      create(:hmis_csv_importer_log, data_source: data_source, status: 'paused', completed_at: nil)
      create(:hmis_csv_importer_log, data_source: data_source, status: 'importing', completed_at: nil)

      expect(paused_log.superseded_by_later_import?).to be(false)
    end

    it 'is true when a later import for the same data source has completed' do
      create(:hmis_csv_importer_log, data_source: data_source, status: 'complete')

      expect(paused_log.superseded_by_later_import?).to be(true)
    end
  end
end
