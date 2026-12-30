###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Address geocoding does not use this gem; see GrdaWarehouse::Place.geocode.
Geocoder.configure(
  ip_lookup: :geoip2,
  geoip2: {
    file: Rails.root.join('lib', 'GeoLite2-City', 'GeoLite2-City.mmdb'),
  },
)
