###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative './shared_context'

RSpec.describe HmisDataQualityTool::Report, type: :model do
  include_context 'DQ Tool test setup'

  let(:project) { create_project(project_type: 1) }
  let(:other_project) { create_project(project_type: 1) }

  def filter_for(project_ids)
    filter = default_filter.dup
    filter.update(project_ids: project_ids)
    filter
  end

  def create_report(project_ids)
    report = HmisDataQualityTool::Report.new(
      user_id: user_with_client_access.id,
      report_name: HmisDataQualityTool::Report.untranslated_title,
      manual: true,
      question_names: [],
    )
    report.filter = filter_for(project_ids)
    report.save!
    report
  end

  describe '#effective_project_ids' do
    it 'returns the new project ids after the filter is replaced' do
      report = create_report([project.id])
      expect(report.effective_project_ids).to eq(Set[project.id])

      report.filter = filter_for([other_project.id])

      expect(report.effective_project_ids).to eq(Set[other_project.id])
    end

    it 'is resolved from the filter the same number of times for any number of clients' do
      larger_project = create_project(project_type: 1)
      create_clients(1, in_project: project)
      create_clients(3, in_project: larger_project)
      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

      single_count = filter_lookup_count(create_report([project.id]), expected_clients: 1)
      several_count = filter_lookup_count(create_report([larger_project.id]), expected_clients: 3)

      expect(single_count).to be_positive
      expect(several_count).to eq(single_count)
    end

    def create_clients(count, in_project:)
      count.times do |i|
        create_enrollment(
          client: create_client_with_warehouse_link,
          project: in_project,
          household_id: "household-#{in_project.id}-#{i}",
        )
      end
    end

    def filter_lookup_count(report, expected_clients:)
      count = 0
      allow(report.filter).to receive(:effective_project_ids).and_wrap_original do |original|
        count += 1
        original.call
      end

      HmisDataQualityTool::Client.calculate(report_items: {}, report: report)

      expect(report.clients.count).to eq(expected_clients)
      count
    end
  end
end
