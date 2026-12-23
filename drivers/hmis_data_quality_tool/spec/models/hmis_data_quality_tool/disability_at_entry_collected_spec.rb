###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative './shared_context'

RSpec.describe HmisDataQualityTool::Enrollment, type: :model do
  include_context 'DQ Tool test setup'

  describe 'disability_at_entry_collected' do
    let(:entry_date) { '2022-11-01'.to_date }
    let(:project) { create_project(project_type: 1) }
    let(:enrollment) do
      create_enrollment(
        client: create_client_with_warehouse_link,
        project: project,
        entry_date: entry_date,
        exit_date: nil,
      )
    end

    # Each disability is [DisabilityType, DisabilityResponse]
    def collected_with(disabilities)
      disabilities.each do |disability_type, disability_response|
        create_disability(
          enrollment: enrollment,
          information_date: entry_date,
          disability_type: disability_type,
          disability_response: disability_response,
        )
      end
      # Create the enrollment even when it has no disabilities
      enrollment
      report = setup_report([project.id])
      report.enrollments.sole.disability_at_entry_collected
    end

    # The HIV and missing-type rows use response 99 so that including them would change the result
    [
      ['there are no disabilities', [], true],
      ['only HIV was not collected', [[8, 99]], true],
      ['only a disability without a type was not collected', [[nil, 99]], true],
      ['a non-HIV disability was collected', [[5, 1]], true],
      ['one of two non-HIV disabilities was not collected', [[5, 1], [9, 99]], false],
      ['a non-HIV disability has no response', [[5, nil]], false],
    ].each do |description, disabilities, expected|
      it "is #{expected} when #{description}" do
        expect(collected_with(disabilities)).to be(expected)
      end
    end
  end
end
