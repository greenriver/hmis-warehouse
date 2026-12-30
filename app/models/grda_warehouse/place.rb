###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module GrdaWarehouse
  class Place < GrdaWarehouseBase
    include HasPiiAttributes

    pii_attr :location, as: :geo_street, required: true
    pii_attr :zipcode, as: :geo_postal_code
    pii_attr :city, as: :geo_locality
    pii_attr :lat_lon, as: :json, level: 1
    pii_attr :lat, as: :geo_street, level: 1
    pii_attr :lon, as: :geo_street, level: 1

    # Addresses are geocoded with Amazon Location Service (Places v2)
    GEOCODING_REGION = 'us-east-1'
    GEOCODING_PAUSE_KEY = ['Geocoding', 'API PAUSE'].freeze
    # The US and its territories, which have their own ISO 3166 codes and their own CoCs
    GEOCODING_COUNTRIES = ['USA', 'PRI', 'VIR', 'GUM', 'ASM', 'MNP'].freeze
    # Territories whose Census name (shape_states.name) differs from their Amazon Location name
    CENSUS_TERRITORY_NAMES = {
      'VIR' => 'United States Virgin Islands',
      'MNP' => 'Commonwealth of the Northern Mariana Islands',
    }.freeze

    # Amazon Location result types that can cover more than one ZIP
    AREA_PLACE_TYPES = ['Country', 'Region', 'SubRegion', 'Locality', 'District', 'SubDistrict'].freeze

    # AWS could not be asked, which is different from AWS finding no match. Batch callers rescue
    # this to retry the record later instead of saving it without coordinates.
    class GeocodingUnavailable < StandardError; end

    belongs_to :shape_zip_code, class_name: 'GrdaWarehouse::Shape::ZipCode', primary_key: 'zcta5ce10', foreign_key: 'zipcode', optional: true
    belongs_to :shape_state, class_name: 'GrdaWarehouse::Shape::State', primary_key: 'name', foreign_key: 'state', optional: true
    belongs_to :cls, class_name: 'ClientLocationHistory::Location', primary_key: [:lat, :lon], foreign_key: [:lat, :lon], optional: true

    scope :with_shape_cocs, -> do
      joins('inner join shape_cocs on ST_Within(ST_SetSRID(ST_Point(places.lon, places.lat), 4326), shape_cocs.geom)')
    end

    # Raises GeocodingUnavailable, see .lookup
    def self.lookup_lat_lon(query: nil, city: nil, state: nil, postalcode: nil)
      place = lookup(query: query, city: city, state: state, postalcode: postalcode)&.lat_lon
      [place.try(:[], 'lat'), place.try(:[], 'lon')]
    end

    # Returns nil when there is no match, and remembers that for a day. Raises GeocodingUnavailable
    # when the place isn't saved yet and AWS can't be asked.
    def self.lookup(query: nil, city: nil, state: nil, postalcode: nil)
      # Saved places already have keys ending in /us
      key = "#{query}/#{city}/#{state}/#{postalcode}/us"

      @places ||= {}
      @places[key] ||= Place.find_by(location: key) || begin
        # Hashed to keep addresses out of cache keys
        no_match_key = ['Geocoding', 'NO MATCH', Digest::SHA256.hexdigest(key)]
        return if Rails.cache.exist?(no_match_key)

        # we see a ton of missing zeros at the beginning of zipcodes, store what we have, but lookup the correct value
        attributes = geocode(query, city, state, postalcode&.rjust(5, '0'))
        if attributes
          Place.create!(location: key, **attributes)
        else
          Rails.cache.write(no_match_key, true, expires_in: 1.day)
          nil
        end
      end
    end

    # Lookups run inside web requests (the client address map), so fail fast and let the pause take over
    def self.geo_places_client
      @geo_places_client ||= Aws::GeoPlaces::Client.new(
        region: GEOCODING_REGION,
        http_open_timeout: 5,
        http_read_timeout: 10,
        retry_mode: 'standard',
        max_attempts: 2, # one retry
      )
    end

    # Returns attributes for a new Place, or nil when there is no match.
    # Raises GeocodingUnavailable when AWS fails, and for a while afterwards.
    def self.geocode(query, city, state, postalcode)
      query_text = [query, city, state, postalcode].compact_blank.join(', ')
      return if query_text.blank?
      raise GeocodingUnavailable if Rails.cache.exist?(GEOCODING_PAUSE_KEY)

      response = geo_places_client.geocode(
        query_text: query_text,
        filter: { include_countries: GEOCODING_COUNTRIES },
        max_results: 1,
        # Required by the AWS Service Terms because we keep the results in the places table
        intended_use: 'Storage',
      )
      item = response.result_items.first
      return unless item&.position.present?
      # ZIPs can be free text, so don't accept a street or another ZIP that happens to match
      return if [query, city, state].all?(&:blank?) && !zip_match?(item, postalcode)

      attributes_from(item)
    rescue Aws::GeoPlaces::Errors::ValidationException => e
      # AWS rejected this query; other addresses can still be looked up
      Sentry.capture_exception(e)
      nil
    rescue Aws::GeoPlaces::Errors::ThrottlingException => e
      # Over the request quota: back off briefly so the client address map recovers soon
      pause_geocoding!(e, 2.minutes)
    rescue Aws::Errors::ServiceError, Aws::Errors::MissingCredentialsError, Aws::Errors::MissingWebIdentityTokenFile, Seahorse::Client::NetworkingError => e
      # Access denied, an AWS outage, or credentials that can't be loaded (STS errors are
      # Aws::Errors::ServiceError too): stop trying for an hour
      pause_geocoding!(e, 1.hour)
    end

    def self.pause_geocoding!(error, duration)
      Sentry.capture_exception(error)
      Rails.cache.write(GEOCODING_PAUSE_KEY, true, expires_in: duration)
      raise GeocodingUnavailable
    end
    private_class_method :pause_geocoding!

    def self.zip_match?(item, postalcode)
      item.place_type == 'PostalCode' && item.address&.postal_code&.first(5) == postalcode.first(5)
    end
    private_class_method :zip_match?

    # Converts an Amazon Location result to the formats earlier rows of the places table were stored in
    def self.attributes_from(item)
      lon, lat = item.position
      west, south, east, north = item.map_view
      bounds = [south, north, west, east].map(&:to_s) if west
      address = item.address
      country = address&.country
      # A city or neighborhood comes with the ZIP of its center, which would count everyone in it under that ZIP
      zipcode = address&.postal_code&.first(5) unless AREA_PLACE_TYPES.include?(item.place_type)

      {
        lat_lon: { lat: lat, lon: lon, bounds: bounds }.with_indifferent_access,
        lat: lat,
        lon: lon,
        city: address&.locality,
        # Most territories are a country without a region
        state: address&.region&.name || CENSUS_TERRITORY_NAMES.fetch(country&.code_3, country&.name),
        # 5-digit ZIP, to match the zip code shapes places.zipcode joins to (drops any +4)
        zipcode: zipcode,
      }
    end
    private_class_method :attributes_from
  end
end
