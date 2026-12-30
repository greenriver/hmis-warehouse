###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::Place, type: :model do
  let(:client) { Aws::GeoPlaces::Client.new(stub_responses: true, region: 'us-east-1') }
  let(:street_item) do
    {
      place_id: 'street',
      place_type: 'PointAddress',
      title: '1 Main St, Boston, MA 02101, United States',
      position: [-71.0589, 42.3601],
      map_view: [-71.06, 42.35, -71.05, 42.37],
      address: { locality: 'Boston', region: { code: 'MA', name: 'Massachusetts' }, postal_code: '02101' },
    }
  end

  let(:zip_item) { street_item.merge(place_id: 'zip', place_type: 'PostalCode', title: '02101, Boston, MA, United States') }

  around do |example|
    example.run
  ensure
    described_class.instance_variable_set(:@places, nil)
  end

  before do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    allow(described_class).to receive(:geo_places_client).and_return(client)
    allow(Sentry).to receive(:capture_exception)
  end

  def paused?
    Rails.cache.read(described_class::GEOCODING_PAUSE_KEY) == true
  end

  describe '.geocode' do
    it 'sends the joined address, limited to the US and its territories, for storage' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      described_class.geocode('1 Main St', 'Boston', 'MA', '02101')

      params = client.api_requests.last[:params]
      expect(params).to include(
        query_text: '1 Main St, Boston, MA, 02101',
        filter: { include_countries: ['USA', 'PRI', 'VIR', 'GUM', 'ASM', 'MNP'] },
        max_results: 1,
        intended_use: 'Storage',
      )
    end

    it 'leaves out blank parts of the address' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      described_class.geocode(nil, '', 'MA', '02101')

      expect(client.api_requests.last[:params][:query_text]).to eq('MA, 02101')
    end

    it 'makes no request when every part is blank' do
      expect(described_class.geocode(nil, '', nil, nil)).to be_nil
      expect(client.api_requests).to be_empty
    end

    it 'returns attributes in the formats the places table stores' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      expect(described_class.geocode('1 Main St', 'Boston', 'MA', '02101')).to eq(
        lat_lon: { 'lat' => 42.3601, 'lon' => -71.0589, 'bounds' => ['42.35', '42.37', '-71.06', '-71.05'] },
        lat: 42.3601,
        lon: -71.0589,
        city: 'Boston',
        state: 'Massachusetts',
        zipcode: '02101',
      )
    end

    it 'keeps only the 5-digit ZIP when the result has a ZIP+4' do
      item = street_item.deep_merge(address: { postal_code: '02101-1234' })
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [item])

      expect(described_class.geocode('1 Main St', nil, nil, nil)).to include(zipcode: '02101')
    end

    { 'city' => 'Locality', 'neighborhood' => 'District' }.each do |area, place_type|
      it "leaves out the ZIP of a #{area}, which is only the ZIP of its center" do
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item.merge(place_type: place_type)])

        expect(described_class.geocode(nil, 'Boston', 'MA', nil)).to include(city: 'Boston', state: 'Massachusetts', zipcode: nil)
      end
    end

    # Country codes and names as returned by Amazon Location; states as named in shape_states
    {
      ['GUM', 'Guam'] => 'Guam',
      ['VIR', 'US Virgin Islands'] => 'United States Virgin Islands',
      ['MNP', 'Northern Mariana Islands'] => 'Commonwealth of the Northern Mariana Islands',
    }.each do |(code, name), state|
      it "uses #{state} as the state when the result is in #{name}, which has no region" do
        item = street_item.merge(address: { country: { code_3: code, name: name } })
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [item])

        expect(described_class.geocode(nil, name, nil, nil)).to include(state: state)
      end
    end

    describe 'with only a ZIP' do
      it 'accepts that ZIP, ignoring any +4' do
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item])

        expect(described_class.geocode(nil, nil, nil, '02101-1234')).to include(zipcode: '02101')
      end

      it 'treats a different ZIP as no match' do
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item])

        expect(described_class.geocode(nil, nil, nil, '99999')).to be_nil
      end

      it 'treats a result that is not a ZIP as no match' do
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

        expect(described_class.geocode(nil, nil, nil, '02101')).to be_nil
      end
    end

    it 'returns nil when nothing matches' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [])

      expect(described_class.geocode(nil, nil, nil, '00000')).to be_nil
      expect(paused?).to be(false)
    end

    it 'returns nil without pausing when AWS rejects the query' do
      client.stub_responses(:geocode, 'ValidationException')

      expect(described_class.geocode('1 Main St', nil, nil, nil)).to be_nil
      expect(paused?).to be(false)
      expect(Sentry).to have_received(:capture_exception).with(instance_of(Aws::GeoPlaces::Errors::ValidationException))
    end

    def paused_after?(duration)
      travel(duration) { paused? }
    end

    def expect_unavailable
      expect { described_class.geocode('1 Main St', nil, nil, nil) }.to raise_error(described_class::GeocodingUnavailable)
    end

    ['AccessDeniedException', 'InternalServerException'].each do |error|
      it "reports geocoding as unavailable and pauses it for an hour on #{error}" do
        client.stub_responses(:geocode, error)

        expect_unavailable
        expect(paused_after?(59.minutes)).to be(true)
        expect(paused_after?(61.minutes)).to be(false)
      end
    end

    it 'pauses for only two minutes when throttled' do
      client.stub_responses(:geocode, 'ThrottlingException')

      expect_unavailable
      expect(paused?).to be(true)
      expect(paused_after?(3.minutes)).to be(false)
    end

    {
      'AWS cannot be reached' => -> { Seahorse::Client::NetworkingError.new(Errno::ECONNREFUSED.new) },
      'credentials cannot be found' => -> { Aws::Errors::MissingCredentialsError.new },
      'the web identity token file is missing' => -> { Aws::Errors::MissingWebIdentityTokenFile.new },
      'credentials cannot be loaded from STS' => -> { Aws::Errors::ServiceError.new(nil, 'Not authorized to perform sts:AssumeRoleWithWebIdentity') },
    }.each do |failure, build_error|
      it "reports geocoding as unavailable and pauses it for an hour when #{failure}" do
        allow(client).to receive(:geocode).and_raise(build_error.call)

        expect_unavailable
        expect(paused_after?(59.minutes)).to be(true)
      end
    end

    it 'skips the request while geocoding is paused' do
      Rails.cache.write(described_class::GEOCODING_PAUSE_KEY, true, expires_in: 1.hour)

      expect_unavailable
      expect(client.api_requests).to be_empty
    end
  end

  describe '.geo_places_client' do
    it 'fails fast, since lookups run inside web requests' do
      allow(described_class).to receive(:geo_places_client).and_call_original
      described_class.instance_variable_set(:@geo_places_client, nil)

      config = described_class.geo_places_client.config

      expect(config.http_open_timeout).to eq(5)
      expect(config.http_read_timeout).to eq(10)
      # max_attempts has no effect in the legacy retry mode
      expect(config.retry_mode).to eq('standard')
      expect(config.max_attempts).to eq(2)
    ensure
      described_class.instance_variable_set(:@geo_places_client, nil)
    end
  end

  describe '.lookup' do
    it 'saves a new place from the result' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      place = described_class.lookup(query: '1 Main St, Boston, MA 02101')

      expect(place).to be_persisted
      expect(place.lat).to eq(42.3601)
      expect(place.lon).to eq(-71.0589)
      expect(place.city).to eq('Boston')
      expect(place.state).to eq('Massachusetts')
      expect(place.zipcode).to eq('02101')
    end

    it 'finds places saved before Amazon Location was used' do
      saved = described_class.create!(location: '///02101/us', lat: 42.3, lon: -71.1, lat_lon: { lat: 42.3, lon: -71.1 })

      expect(described_class.lookup(postalcode: '02101')).to eq(saved)
      expect(client.api_requests).to be_empty
    end

    it 'pads a short zip code before looking it up' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item])

      described_class.lookup(postalcode: '2101')

      expect(client.api_requests.last[:params][:query_text]).to eq('02101')
    end

    it 'uses the saved place without calling AWS again' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item])
      described_class.lookup(postalcode: '02101')
      described_class.instance_variable_set(:@places, nil)

      described_class.lookup(postalcode: '02101')

      expect(client.api_requests.size).to eq(1)
    end

    it 'returns nil and saves nothing when there is no match' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [])

      expect(described_class.lookup(postalcode: '00000')).to be_nil
      expect(described_class.count).to eq(0)
    end

    {
      'has no match' => { pricing_bucket: 'Stored', result_items: [] },
      'is rejected by AWS' => 'ValidationException',
    }.each do |outcome, response|
      it "waits a day before asking again about an address that #{outcome}" do
        client.stub_responses(:geocode, response)

        2.times { expect(described_class.lookup(query: 'Nowhere')).to be_nil }
        expect(client.api_requests.size).to eq(1)

        travel(25.hours) { described_class.lookup(query: 'Nowhere') }
        expect(client.api_requests.size).to eq(2)
      end
    end

    it 'asks again after an AWS failure, which is not a missing match' do
      client.stub_responses(:geocode, 'AccessDeniedException')
      expect { described_class.lookup(postalcode: '02101') }.to raise_error(described_class::GeocodingUnavailable)

      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item])
      travel(61.minutes) { expect(described_class.lookup(postalcode: '02101')).to be_persisted }
    end

    it 'reports geocoding as unavailable and saves nothing when AWS fails' do
      client.stub_responses(:geocode, 'AccessDeniedException')

      expect { described_class.lookup(postalcode: '02101') }.to raise_error(described_class::GeocodingUnavailable)
      expect(described_class.count).to eq(0)
    end

    it 'still returns saved places while geocoding is paused' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item])
      saved = described_class.lookup(postalcode: '02101')
      described_class.instance_variable_set(:@places, nil)
      Rails.cache.write(described_class::GEOCODING_PAUSE_KEY, true, expires_in: 1.hour)

      expect(described_class.lookup(postalcode: '02101')).to eq(saved)
    end
  end

  describe 'the client address map' do
    {
      'an enrollment' => -> { build(:hud_enrollment, last_permanent_zip: '02101') },
      'an HMIS client' => -> { GrdaWarehouse::HmisClient.new(processed_fields: { 'hud_last_permanent_zip' => '02101' }) },
    }.each do |description, build_record|
      it "gets a pin for #{description}, even when the result has no map view" do
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [zip_item.except(:map_view)])

        expect(instance_exec(&build_record).address_lat_lon).to include(lat: 42.3601, lon: -71.0589)
      end

      it "gets no pin for #{description} with only a ZIP when the result is something else" do
        client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

        expect(instance_exec(&build_record).address_lat_lon).to be_nil
      end

      it "gets no pin for #{description} when geocoding is unavailable" do
        client.stub_responses(:geocode, 'AccessDeniedException')

        expect(instance_exec(&build_record).address_lat_lon).to be_nil
      end
    end
  end
end
