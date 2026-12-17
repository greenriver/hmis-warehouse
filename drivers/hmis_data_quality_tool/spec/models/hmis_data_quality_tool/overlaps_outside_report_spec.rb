###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'HmisDataQualityTool items #overlaps_outside_report?', type: :model do
  [HmisDataQualityTool::Enrollment, HmisDataQualityTool::CurrentLivingSituation, HmisDataQualityTool::Inventory].each do |item_class|
    it "is false for #{item_class.name}, which has no overlap details" do
      expect(item_class.new.overlaps_outside_report?(item_class.detail_headers.keys)).to be(false)
    end
  end

  describe HmisDataQualityTool::Client do
    let(:inside) { { 'id' => 1, 'project_id' => 10 } }
    let(:outside) { { 'id' => 2, 'project_id' => 20, 'outside_report' => true } }

    it 'is true when a listed overlap column has an entry outside the report' do
      item = described_class.new(overlapping_entry_exit_details: [[inside, outside]])

      expect(item.overlaps_outside_report?([:overlapping_entry_exit_details])).to be(true)
    end

    it 'ignores entries outside the report in overlap columns that are not listed' do
      item = described_class.new(overlapping_entry_exit_details: [[inside, outside]], overlapping_nbn_details: [[inside, inside]])

      expect(item.overlaps_outside_report?([:overlapping_nbn_details])).to be(false)
    end
  end
end
