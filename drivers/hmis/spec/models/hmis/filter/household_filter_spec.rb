###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::Filter::HouseholdFilter do
  let!(:data_source) { create(:hmis_data_source) }
  let!(:project) { create(:hmis_hud_project, data_source: data_source) }
  let!(:other_project) { create(:hmis_hud_project, data_source: data_source) }
  let(:holder) { create(:hmis_hud_client, data_source: data_source) }

  before { create(:external_id_type, data_source: data_source, namespace: 'legacy_a') }

  def enrollment_in(project, **attributes)
    create(:hmis_hud_enrollment, data_source: data_source, project: project, **attributes)
  end

  def household_ids(term)
    input = Types::HmisSchema::Household.filter_options_type.new(nil, ruby_kwargs: { search_term: term.dup }, context: nil, defaults_used: Set.new)
    described_class.new(input).filter_scope(project.households).map(&:household_id)
  end

  it 'returns the household of an external ID holder when the term is an enrollment ID in another project' do
    record = enrollment_in(other_project)
    create(:legacy_external_id, source: holder, value: record.id.to_s)
    held = enrollment_in(project, client: holder)
    enrollment_in(project)

    expect(household_ids(record.id.to_s)).to eq([held.household_id])
  end

  it "omits an external ID holder's household in another project" do
    record = enrollment_in(project)
    create(:legacy_external_id, source: holder, value: record.id.to_s)
    enrollment_in(other_project, client: holder)

    expect(household_ids(record.id.to_s)).to eq([record.household_id])
  end
end
