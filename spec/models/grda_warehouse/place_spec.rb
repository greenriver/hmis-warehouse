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

    it 'presents the result in the formats the places table stores' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      result = described_class.geocode('1 Main St', 'Boston', 'MA', '02101')

      expect(result.coordinates).to eq([42.3601, -71.0589])
      expect(result.boundingbox).to eq(['42.35', '42.37', '-71.06', '-71.05'])
      expect(result.town).to eq('Boston')
      expect(result.state).to eq('Massachusetts')
      expect(result.postal_code).to eq('02101')
    end

    it 'uses a box around the point when the result has no map view' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item.except(:map_view)])

      expect(described_class.geocode('1 Main St', nil, nil, nil).boundingbox).to eq(['42.3601', '42.3601', '-71.0589', '-71.0589'])
    end

    it 'keeps only the 5-digit ZIP when the result has a ZIP+4' do
      item = street_item.deep_merge(address: { postal_code: '02101-1234' })
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [item])

      expect(described_class.geocode('1 Main St', nil, nil, nil).postal_code).to eq('02101')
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

    ['AccessDeniedException', 'InternalServerException'].each do |error|
      it "returns nil and pauses lookups for an hour on #{error}" do
        client.stub_responses(:geocode, error)

        expect(described_class.geocode('1 Main St', nil, nil, nil)).to be_nil
        expect(paused_after?(59.minutes)).to be(true)
        expect(paused_after?(61.minutes)).to be(false)
      end
    end

    it 'pauses lookups for only two minutes when throttled' do
      client.stub_responses(:geocode, 'ThrottlingException')

      expect(described_class.geocode('1 Main St', nil, nil, nil)).to be_nil
      expect(paused?).to be(true)
      expect(paused_after?(3.minutes)).to be(false)
    end

    {
      'AWS cannot be reached' => -> { Seahorse::Client::NetworkingError.new(Errno::ECONNREFUSED.new) },
      'credentials cannot be found' => -> { Aws::Errors::MissingCredentialsError.new },
      'credentials cannot be loaded from STS' => -> { Aws::Errors::ServiceError.new(nil, 'Not authorized to perform sts:AssumeRoleWithWebIdentity') },
    }.each do |failure, build_error|
      it "returns nil and pauses lookups for an hour when #{failure}" do
        allow(client).to receive(:geocode).and_raise(build_error.call)

        expect(described_class.geocode('1 Main St', nil, nil, nil)).to be_nil
        expect(paused_after?(59.minutes)).to be(true)
      end
    end

    it 'skips the request while lookups are paused' do
      Rails.cache.write(described_class::GEOCODING_PAUSE_KEY, true, expires_in: 1.hour)

      expect(described_class.geocode('1 Main St', nil, nil, nil)).to be_nil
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
      expect(config.retry_limit).to eq(1)
    ensure
      described_class.instance_variable_set(:@geo_places_client, nil)
    end
  end

  describe '.geocoding_paused?' do
    it 'is true after an AWS failure and false otherwise' do
      expect(described_class.geocoding_paused?).to be(false)

      client.stub_responses(:geocode, 'ThrottlingException')
      described_class.geocode('1 Main St', nil, nil, nil)

      expect(described_class.geocoding_paused?).to be(true)
    end
  end

  describe '.lookup' do
    it 'saves a new place from the result' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      place = described_class.lookup(query: '1 Main St, Boston, MA 02101')

      expect(place).to be_persisted
      expect(place.lat).to eq(42.3601)
      expect(place.lon).to eq(-71.0589)
      expect(place.lat_lon['bounds']).to eq(['42.35', '42.37', '-71.06', '-71.05'])
      expect(place.city).to eq('Boston')
      expect(place.state).to eq('Massachusetts')
      expect(place.zipcode).to eq('02101')
    end

    it 'returns bounds through lookup_lat_lon even when the result has no map view, so callers show the pin' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item.except(:map_view)])

      lat, lon, bounds = described_class.lookup_lat_lon(postalcode: '02101')

      expect([lat, lon]).to eq([42.3601, -71.0589])
      expect(bounds).to be_present
    end

    it 'pads a short zip code before looking it up' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])

      described_class.lookup(postalcode: '2101')

      expect(client.api_requests.last[:params][:query_text]).to eq('02101')
    end

    it 'uses the saved place without calling AWS again' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])
      described_class.lookup(postalcode: '02101')
      described_class.instance_variable_set(:@places, nil)

      described_class.lookup(postalcode: '02101')

      expect(client.api_requests.size).to eq(1)
    end

    it 'returns nil and saves nothing when the lookup fails' do
      client.stub_responses(:geocode, 'AccessDeniedException')

      expect(described_class.lookup(postalcode: '02101')).to be_nil
      expect(described_class.count).to eq(0)
    end

    it 'still returns saved places while geocoding is paused' do
      client.stub_responses(:geocode, pricing_bucket: 'Stored', result_items: [street_item])
      saved = described_class.lookup(postalcode: '02101')
      described_class.instance_variable_set(:@places, nil)
      Rails.cache.write(described_class::GEOCODING_PAUSE_KEY, true, expires_in: 1.hour)

      expect(described_class.lookup(postalcode: '02101')).to eq(saved)
    end
  end
end
