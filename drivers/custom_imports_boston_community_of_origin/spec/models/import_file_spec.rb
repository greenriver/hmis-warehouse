###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CustomImportsBostonCommunityOfOrigin::ImportFile, type: :model do
  it 'imports rows from file' do
    importer = CustomImportsBostonCommunityOfOrigin::ImportFile.new(summary: [])
    import(importer, 'locations.csv')

    expect(CustomImportsBostonCommunityOfOrigin::Row.count).to eq(3)
  end

  describe 'with context' do
    let!(:wc) { create :fixed_warehouse_client }
    let!(:e1) { create :hud_enrollment, personal_id: wc.source.personal_id, enrollment_id: 'E-1', data_source_id: wc.source.data_source_id }
    let!(:e2) { create :hud_enrollment, personal_id: wc.source.personal_id, enrollment_id: 'E-2', data_source_id: wc.source.data_source_id, last_permanent_zip: '05301' }

    let(:geo_places_client) do
      Aws::GeoPlaces::Client.new(
        stub_responses: {
          geocode: {
            pricing_bucket: 'Stored',
            result_items: [
              {
                place_id: 'allston',
                place_type: 'PostalCode',
                title: '02134, Boston, MA, United States',
                position: [-71.1, 42.3],
                map_view: [-71.2, 42.2, -71.0, 42.4],
                address: { locality: 'Boston', region: { name: 'Massachusetts' }, postal_code: '02134' },
              },
            ],
          },
        },
        region: 'us-east-1',
      )
    end

    before do
      allow(GrdaWarehouse::Place).to receive(:geo_places_client).and_return(geo_places_client)
    end

    it 'creates locations' do
      c1 = wc.source
      config = GrdaWarehouse::CustomImports::Config.create(data_source_id: c1.data_source_id)
      importer = CustomImportsBostonCommunityOfOrigin::ImportFile.create!(config: config, summary: [])
      import(importer, 'locations.csv')
      # The fixture's client ids only match the PersonalID sequence in the first example to create a client
      importer.rows.update_all(personal_id: wc.source.personal_id)
      importer.class.process_locations
      GrdaWarehouse::Hud::Enrollment.maintain_location_histories

      expect(importer.rows.first.client_location).to be_present
      expect(e2.client_location).to be_present
    end

    describe 'when geocoding is down' do
      # The test cache is a null store, so these also show that a record is kept for the next run
      # when the pause has already expired
      before do
        GrdaWarehouse::Place.instance_variable_set(:@places, nil)
      end

      it 'leaves enrollments for the next run instead of saving them without coordinates' do
        geo_places_client.stub_responses(:geocode, 'AccessDeniedException')
        GrdaWarehouse::Hud::Enrollment.maintain_location_histories

        expect(e2.reload.client_location).to be_nil

        geo_places_client.stub_responses(
          :geocode,
          pricing_bucket: 'Stored',
          result_items: [{ place_id: 'brattleboro', place_type: 'PostalCode', title: '05301, Brattleboro, VT, United States', position: [-72.5, 42.9], map_view: [-72.6, 42.8, -72.4, 43.0], address: { postal_code: '05301' } }],
        )
        GrdaWarehouse::Hud::Enrollment.maintain_location_histories

        expect(e2.reload.client_location.lat).to eq(42.9)
      end

      it 'keeps import rows dirty so the next run processes them' do
        config = GrdaWarehouse::CustomImports::Config.create(data_source_id: wc.source.data_source_id)
        importer = CustomImportsBostonCommunityOfOrigin::ImportFile.create!(config: config, summary: [])
        import(importer, 'locations.csv')
        # The fixture's client ids only match the PersonalID sequence in the first example to create a client
        importer.rows.update_all(personal_id: wc.source.personal_id)
        geo_places_client.stub_responses(:geocode, 'AccessDeniedException')

        importer.class.process_locations

        processable = importer.rows.select { |row| row.client.present? && row.enrollment.present? }
        expect(processable).to be_present
        expect(processable.map(&:reload)).to all(have_attributes(dirty: true))
      end
    end
  end

  def import(model, fixture)
    contents = File.read(::File.join('drivers/custom_imports_boston_community_of_origin/spec/fixtures', fixture))
    sheet = ::Roo::CSV.new(StringIO.new(contents))
    sheet.parse(headers: true).drop(1)
    model.load_csv(sheet)
  end
end
