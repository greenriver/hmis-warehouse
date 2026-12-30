###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'uri'
require 'net/http'
module EccoviaData
  class Credential < ::GrdaWarehouse::RemoteCredential
    # Docs: https://apidoc.eccovia.com/
    alias_attribute :subscriptionkey, :username

    # Can't use alias_attribute here due to RemoteCredential's use of attr_encrypted(:password)
    def apikey = password

    def apikey=(value)
      self.password = value
    end

    PAGE_SIZE = 25

    class RequestError < StandardError; end

    # Note, CRQL queries are paginated at 25 by default, if more than 25 results are needed
    # and 25 results are returned, continue to fetch additional queries incrementing the page argument
    def get_json(query, page: nil)
      url = URI([endpoint, query].compact.join('/'))
      if page.present?
        params = Hash[URI.decode_www_form(url.query || '')].merge(pageNo: page)
        url.query = URI.encode_www_form(params)
      end
      https = Net::HTTP.new(url.host, url.port)
      https.use_ssl = true

      request = Net::HTTP::Get.new(url)
      request['Ocp-Apim-Subscription-Key'] = subscriptionkey
      request['Authorization'] = "ApiKey #{apikey}"
      response = https.request(request)
      unless response.is_a?(Net::HTTPSuccess)
        # Omit the query string and response body, they may contain client identifiers
        raise RequestError, "Eccovia API returned HTTP #{response.code} (#{response.content_type}) for GET #{url.host}#{url.path}"
      end

      response.read_body
    end

    def get(query, page: nil)
      results = Oj.load(get_json(query, page: page))
      if results['errors'].present?
        puts "FAILED: #{query}"
        raise results['errors'].join('; ')
      end
      return [] unless results['data'].present?

      results['data']['Table1']
    end

    def get_all_in_batches(query)
      i = 1
      loop do
        data = get(query, page: i)
        yield(data)
        break if data.blank? || data.count < PAGE_SIZE

        i += 1
      end
    end

    def get_all(query)
      results = []
      i = 1
      loop do
        data = get(query, page: i)
        results += data
        break if data.blank? || data.count < PAGE_SIZE

        i += 1
      end
      results
    end

    def post(query, body)
      url = URI([endpoint, query].compact.join('/'))
      https = Net::HTTP.new(url.host, url.port)
      https.use_ssl = true

      request = Net::HTTP::Post.new(url)
      request['Content-Type'] = 'application/json'
      request['Ocp-Apim-Subscription-Key'] = subscriptionkey
      request['Authorization'] = "ApiKey #{apikey}"
      request.body = Oj.dump(body)
      response = https.request(request)
      response.read_body
    end

    def describe(table)
      # Client table cmClient
      # Enrollment table Enrollment
      # VISPDAT table VISPDAT
      query = "cto/#{table}/description"
      Oj.load(get_json(query))
    end

    def fields(table)
      describe(table)['metadata'].map { |m| m['attributeName'] }
    end
  end
end
