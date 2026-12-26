###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Token, type: :model do
  describe '.valid' do
    let!(:without_expiry) { described_class.tokenize('/clients/1/notes') }
    let!(:unexpired) { described_class.create!(token: SecureRandom.uuid, path: '/clients/2/notes', expires_at: 1.day.from_now) }
    let!(:expired) { described_class.create!(token: SecureRandom.uuid, path: '/clients/3/notes', expires_at: 1.day.ago) }
    let!(:too_old) { described_class.create!(token: SecureRandom.uuid, path: '/clients/4/notes', created_at: 2.months.ago) }

    it 'returns recent tokens that have no expiry or have not expired' do
      expect(described_class.valid).to contain_exactly(without_expiry, unexpired)
    end
  end
end
