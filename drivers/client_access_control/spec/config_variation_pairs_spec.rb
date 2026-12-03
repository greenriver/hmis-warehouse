###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ClientAccessControl::ConfigVariationPairs do
  it 'uses only allowed values, one per setting, in every row' do
    values_by_key = described_class.values_by_key

    invalid_rows = described_class::ROWS.reject do |row|
      next false unless row.size == described_class::KEYS.size

      described_class::KEYS.zip(row).all? do |key, value|
        values_by_key[key].include?(value)
      end
    end

    expect(invalid_rows).to be_empty
  end

  it 'covers every pair of values across the settings' do
    values_by_key = described_class.values_by_key
    rows = described_class.variations

    required_pairs = described_class::KEYS.combination(2).flat_map do |key_a, key_b|
      values_by_key[key_a].product(values_by_key[key_b]).map do |value_a, value_b|
        { key_a => value_a, key_b => value_b }
      end
    end
    missing_pairs = required_pairs.reject do |pair|
      rows.any? { |row| row >= pair }
    end

    expect(missing_pairs).to be_empty
  end
end
