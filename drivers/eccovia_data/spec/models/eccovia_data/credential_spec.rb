###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe EccoviaData::Credential, type: :model do
  let(:credential) do
    described_class.new(
      endpoint: 'https://eccovia.example.com',
      username: 'test-subscription-key',
      password: 'test-api-key',
    )
  end
  let(:query) { "crql?q=select ClientID from cmClient where ClientID in ('12345')" }

  def stub_eccovia(path: '/crql', **response)
    stub_request(:get, "https://eccovia.example.com#{path}").
      with(query: hash_including({})).
      to_return(**response)
  end

  describe 'attribute assignment' do
    it 'assigns apikey correctly' do
      credential = described_class.new(
        endpoint: 'https://api.example.com',
        subscriptionkey: 'sub123',
        apikey: 'key123',
      )
      expect(credential.apikey).to eq('key123')
    end
  end

  describe '#get' do
    it 'returns the rows from a successful response' do
      rows = [{ 'ClientID' => '12345' }]
      stub_eccovia(status: 200, body: { data: { Table1: rows } }.to_json)

      expect(credential.get(query)).to eq(rows)
    end

    it 'raises the errors reported in a successful response' do
      stub_eccovia(status: 200, body: { errors: ['Invalid query'] }.to_json)

      expect { credential.get(query) }.to raise_error(RuntimeError, 'Invalid query')
    end

    it 'reports the HTTP status when the request is refused with a non-JSON body' do
      stub_eccovia(
        status: 403,
        body: '<html>Forbidden 12345</html>',
        headers: { 'Content-Type' => 'text/html' },
      )

      # The exact message shows that the query, response body, and credentials are left out
      expect { credential.get(query) }.to raise_error(
        EccoviaData::Credential::RequestError,
        'Eccovia API returned HTTP 403 (text/html) for GET eccovia.example.com/crql',
      )
    end

    it 'raises for an empty or JSON error response' do
      stub_eccovia(status: 500, body: '')
      expect { credential.get(query) }.to raise_error(EccoviaData::Credential::RequestError, /HTTP 500/)

      stub_eccovia(status: 401, body: { message: 'Access denied' }.to_json)
      expect { credential.get(query) }.to raise_error(EccoviaData::Credential::RequestError, /HTTP 401/)
    end
  end

  describe '#describe' do
    it 'reports the HTTP status when the request is refused' do
      stub_eccovia(path: '/cto/cmClient/description', status: 403, body: 'Forbidden')

      expect { credential.describe('cmClient') }.to raise_error(EccoviaData::Credential::RequestError, /HTTP 403/)
    end
  end
end
