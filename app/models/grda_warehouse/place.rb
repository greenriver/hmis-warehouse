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

    include NotifierConfig

    # Addresses are geocoded with Amazon Location Service (Places v2), a HIPAA-eligible AWS service.
    # See https://github.com/greenriver/devops-requests/issues/3507
    GEOCODING_REGION = 'us-east-1'
    GEOCODING_PAUSE_KEY = ['Geocoding', 'API PAUSE'].freeze
    # The US and its territories, which have their own ISO 3166 codes and their own CoCs
    GEOCODING_COUNTRIES = ['USA', 'PRI', 'VIR', 'GUM', 'ASM', 'MNP'].freeze

    belongs_to :shape_zip_code, class_name: 'GrdaWarehouse::Shape::ZipCode', primary_key: 'zcta5ce10', foreign_key: 'zipcode', optional: true
    belongs_to :shape_state, class_name: 'GrdaWarehouse::Shape::State', primary_key: 'name', foreign_key: 'state', optional: true
    belongs_to :cls, class_name: 'ClientLocationHistory::Location', primary_key: [:lat, :lon], foreign_key: [:lat, :lon], optional: true

    scope :with_shape_cocs, -> do
      joins('inner join shape_cocs on ST_Within(ST_SetSRID(ST_Point(places.lon, places.lat), 4326), shape_cocs.geom)')
    end

    def self.lookup_lat_lon(query: nil, city: nil, state: nil, postalcode: nil, country: 'us')
      place = lookup(query: query, city: city, state: state, postalcode: postalcode, country: country)&.lat_lon
      [place.try(:[], 'lat'), place.try(:[], 'lon'), place.try(:[], 'bounds')]
    end

    # country only forms part of the cache key; every search is limited to GEOCODING_COUNTRIES
    def self.lookup(query: nil, city: nil, state: nil, postalcode: nil, country: 'us')
      key = "#{query}/#{city}/#{state}/#{postalcode}/#{country}"

      @places ||= {}
      place = @places[key] # Look in memory cache
      place = @places[key] = Place.find_by(location: key) if place.blank? # Look in database
      if place.blank?
        return if geocoding_paused?

        place = @places[key] = begin
          # we see a ton of missing zeros at the beginning of zipcodes, store what we have, but lookup the correct value
          nr = geocode(query, city, state, postalcode&.rjust(5, '0'))
          if nr.present?
            lat = nr.coordinates.first
            lon = nr.coordinates.last
            lat_lon = { lat: lat, lon: lon, bounds: nr.boundingbox }.with_indifferent_access
            Place.create!(
              location: key,
              lat_lon: lat_lon,
              lat: lat,
              lon: lon,
              city: nr.town,
              state: nr.state,
              zipcode: nr.postal_code,
            )
          end
        end
      end
      place
    rescue StandardError => e
      send_single_notification("Error geocoding an address.: #{e.message}", 'GeocodingWarning')
      Sentry.capture_exception(e)
      nil
    end

    # Lookups run inside web requests (the client address map), so fail fast and let the pause take over
    def self.geo_places_client
      @geo_places_client ||= Aws::GeoPlaces::Client.new(
        region: GEOCODING_REGION,
        http_open_timeout: 5,
        http_read_timeout: 10,
        retry_limit: 1,
      )
    end

    # True for a while after AWS failed. Batch callers check this after a lookup that returned
    # nothing, so they can retry the record later instead of saving it without coordinates.
    def self.geocoding_paused?
      Rails.cache.read(GEOCODING_PAUSE_KEY).present?
    end

    # Returns a GeocodedPlace, or nil when there is no match or the lookup failed.
    def self.geocode(query, city, state, postalcode)
      return if geocoding_paused?

      query_text = [query, city, state, postalcode].compact_blank.join(', ')
      return if query_text.blank?

      response = geo_places_client.geocode(
        query_text: query_text,
        filter: { include_countries: GEOCODING_COUNTRIES },
        max_results: 1,
        # Required by the AWS Service Terms because we keep the results in the places table
        intended_use: 'Storage',
      )
      item = response.result_items.first
      GeocodedPlace.new(item) if item&.position.present?
    rescue Aws::GeoPlaces::Errors::ValidationException => e
      # AWS rejected this query; other addresses can still be looked up
      Sentry.capture_exception(e)
      nil
    rescue Aws::GeoPlaces::Errors::ThrottlingException => e
      # Over the request quota: back off briefly so the client address map recovers soon
      Sentry.capture_exception(e)
      Rails.cache.write(GEOCODING_PAUSE_KEY, true, expires_in: 2.minutes)
      nil
    rescue Aws::Errors::ServiceError, Aws::Errors::MissingCredentialsError, Seahorse::Client::NetworkingError => e
      # Access denied, an AWS outage, or credentials that can't be loaded (STS errors are
      # Aws::Errors::ServiceError too): stop trying for an hour
      Sentry.capture_exception(e)
      Rails.cache.write(GEOCODING_PAUSE_KEY, true, expires_in: 1.hour)
      nil
    end

    # Presents an Amazon Location result with the methods .lookup reads, in the formats
    # earlier rows of the places table were stored in.
    class GeocodedPlace
      def initialize(item)
        @item = item
      end

      # [lat, lon]; Amazon Location gives [lon, lat]
      def coordinates
        @item.position.reverse
      end

      # [south, north, west, east] as strings; Amazon Location gives [west, south, east, north].
      # Callers only show a pin when bounds are present, so a result without a map view gets
      # a box around its point.
      def boundingbox
        west, south, east, north = @item.map_view
        if west.nil?
          lat, lon = coordinates
          south = north = lat
          west = east = lon
        end

        [south, north, west, east].map(&:to_s)
      end

      def town
        @item.address&.locality
      end

      def state
        @item.address&.region&.name
      end

      # 5-digit ZIP, to match the zip code shapes places.zipcode joins to (drops any +4)
      def postal_code
        @item.address&.postal_code&.first(5)
      end
    end
  end
end
