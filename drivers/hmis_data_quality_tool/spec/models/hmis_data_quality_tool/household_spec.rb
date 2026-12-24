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

  let(:project) { create_project(project_type: 3) }
  # default_filter covers 2022-10-01 to 2023-09-30
  let(:entry_date) { '2022-11-01'.to_date }

  def create_member(dob: '1980-01-01'.to_date, relationship: 1, household_id: 'hh-a', entered_on: entry_date, veteran_status: 0, destination_veteran_status: veteran_status, in_project: project, exited_on: nil)
    client = create_client_with_warehouse_link(dob: dob, veteran_status: veteran_status)
    client.destination_client.update!(VeteranStatus: destination_veteran_status)
    create_enrollment(
      client: client,
      project: in_project,
      entry_date: entered_on,
      exit_date: exited_on,
      relationship_to_ho_h: relationship,
      household_id: household_id,
    )
  end

  def report_item(report, enrollment)
    report.enrollments.find_by!(enrollment_id: enrollment.id)
  end

  describe 'household values on report enrollments' do
    it 'uses the ages of every member and counts the heads of household' do
      # Entered before the report start, so ages are as of 2022-10-01: 42, 16 and 11
      entered_on = '2021-01-15'.to_date
      members = [
        create_member(dob: '1980-01-01'.to_date, relationship: 1, entered_on: entered_on),
        create_member(dob: '2006-06-01'.to_date, relationship: 2, entered_on: entered_on),
        create_member(dob: '2011-06-01'.to_date, relationship: 2, entered_on: entered_on),
      ]
      # A different household must not affect the values
      other = create_member(dob: '1940-01-01'.to_date, relationship: 2, household_id: 'hh-b')

      report = setup_report([project.id])

      expect(report.household(data_source.id, 'hh-a').map(&:age)).to eq([42, 16, 11])
      members.each do |enrollment|
        item = report_item(report, enrollment)
        expect(item).to have_attributes(
          household_min_age: 11,
          household_max_age: 42,
          head_of_household_count: 1,
        )
      end
      expect(report_item(report, other)).to have_attributes(
        household_min_age: 82,
        household_max_age: 82,
        head_of_household_count: 0,
      )
    end

    it 'ignores household members outside the report projects or date range' do
      entered_on = '2021-01-15'.to_date
      member = create_member(dob: '1980-01-01'.to_date, entered_on: entered_on)
      # Each excluded member is a veteran HoH, and would change the maximum or minimum age
      create_member(
        dob: '1940-01-01'.to_date,
        veteran_status: 1,
        entered_on: entered_on,
        in_project: create_project(project_type: 3),
      )
      create_member(
        dob: '2011-06-01'.to_date,
        veteran_status: 1,
        entered_on: entered_on,
        exited_on: '2022-06-01'.to_date, # before the report start
      )

      report = setup_report([project.id])

      expect(report_item(report, member)).to have_attributes(
        household_min_age: 42,
        household_max_age: 42,
        head_of_household_count: 1,
        hh_veteran_count: 0,
        hoh_veteran: 0,
      )
    end

    it 'counts a veteran whose status is only on the destination client' do
      hoh = create_member(relationship: 1, veteran_status: 0, destination_veteran_status: 1)
      member = create_member(relationship: 2, veteran_status: 0)

      report = setup_report([project.id])

      [hoh, member].each do |enrollment|
        expect(report_item(report, enrollment)).to have_attributes(hh_veteran_count: 1, hoh_veteran: 1)
      end
    end

    it 'does not count a veteran whose status is only on the source client' do
      hoh = create_member(relationship: 1, veteran_status: 1, destination_veteran_status: 0)
      member = create_member(relationship: 2, veteran_status: 1, destination_veteran_status: 1)

      report = setup_report([project.id])

      [hoh, member].each do |enrollment|
        expect(report_item(report, enrollment)).to have_attributes(hh_veteran_count: 1, hoh_veteran: 0)
      end
    end

    describe 'annual_expected' do
      # Anniversary is 2023-05-01, after the member below entered
      let(:over_a_year_before_report_end) { '2022-05-01'.to_date }

      it 'uses the entry date of the head of household' do
        create_member(relationship: 1, entered_on: over_a_year_before_report_end)
        member = create_member(relationship: 2, entered_on: entry_date)

        item = report_item(setup_report([project.id]), member)

        expect(item.annual_expected).to be(true)
        expect(item.enrollment_anniversary_date).to eq('2023-05-01'.to_date)
      end

      it 'is not expected when the household has no head of household' do
        member = create_member(relationship: 2, entered_on: over_a_year_before_report_end)

        item = report_item(setup_report([project.id]), member)

        expect(item.annual_expected).to be_blank
      end

      it 'uses the enrollment itself when a head of household has no HouseholdID' do
        hoh = create_member(relationship: 1, household_id: nil, entered_on: over_a_year_before_report_end)

        item = report_item(setup_report([project.id]), hoh)

        expect(item.annual_expected).to be(true)
        expect(item.enrollment_anniversary_date).to eq('2023-05-01'.to_date)
        expect(item.hoh_veteran).to be_nil
      end
    end

    it 'loads service history with the same number of queries for any number of enrollments' do
      larger_project = create_project(project_type: 3)
      create_member(household_id: 'hh-a')
      4.times { |i| create_member(household_id: "hh-#{i}", in_project: larger_project) }

      single_report = setup_report([project.id])
      several_report = setup_report([larger_project.id])

      single_count = enrollment_step_service_history_queries(single_report, expected_enrollments: 1)
      several_count = enrollment_step_service_history_queries(several_report, expected_enrollments: 4)

      expect(single_count).to be_positive
      expect(several_count).to eq(single_count)
    end

    # Loads the enrollments and builds their report items, as Enrollment.calculate does, without saving
    def enrollment_step_service_history_queries(report, expected_enrollments:)
      count = 0
      counter = ->(*, payload) do
        next if payload[:cached] || payload[:name] == 'SCHEMA'

        count += 1 if payload[:sql].include?('FROM "service_history_enrollments"')
      end
      item_builder = HmisDataQualityTool::Enrollment.new
      items = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        HmisDataQualityTool::Enrollment.enrollment_scope(report).map do |enrollment|
          item_builder.report_item_fields_from_enrollment(
            report_items: {},
            enrollment: enrollment,
            report: report,
          )
        end
      end
      expect(items.count).to eq(expected_enrollments)
      count
    end
  end

  describe '#household' do
    # Unlike setup_report, does not run the report or rebuild service history
    def new_report(project_ids)
      filter = default_filter.dup
      filter.update(project_ids: project_ids)
      report = HmisDataQualityTool::Report.new(user_id: user_with_client_access.id)
      report.filter = filter
      report
    end

    def rebuild_service_history
      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
    end

    # Keeping records here would hold every client and enrollment in memory for the whole run
    it 'returns plain values instead of database records' do
      create_member(veteran_status: 1)
      rebuild_service_history

      members = new_report([project.id]).household(data_source.id, 'hh-a')

      expected_member = HmisDataQualityTool::Report::HouseholdMember.new(
        age: 42,
        head_of_household: true,
        veteran: true,
        first_date_in_program: entry_date,
      )
      expect(members).to eq([expected_member])
    end

    it 'treats a member whose destination client was deleted as a non-veteran' do
      enrollment = create_member(veteran_status: 1)
      rebuild_service_history
      enrollment.client.destination_client.update_columns(DateDeleted: Time.current)

      members = new_report([project.id]).household(data_source.id, 'hh-a')

      expect(members.map(&:veteran?)).to eq([false])
    end

    it 'runs the same number of enrollment and client queries for any number of enrollments' do
      larger_project = create_project(project_type: 3)
      create_member(household_id: 'hh-a')
      4.times { |i| create_member(household_id: "hh-#{i}", in_project: larger_project) }
      rebuild_service_history

      single_counts = household_query_counts(new_report([project.id]), expected_household_ids: ['hh-a'])
      several_counts = household_query_counts(
        new_report([larger_project.id]),
        expected_household_ids: ['hh-0', 'hh-1', 'hh-2', 'hh-3'],
      )

      expect(single_counts.values).to all(be_positive)
      expect(several_counts).to eq(single_counts)
    end

    # Counts only the two tables household loads per member; the filter's own lookups are memoized
    def household_query_counts(report, expected_household_ids:)
      counts = { 'service_history_enrollments' => 0, 'Client' => 0 }
      counter = ->(*, payload) do
        next if payload[:cached] || payload[:name] == 'SCHEMA'

        counts.each_key do |table|
          counts[table] += 1 if payload[:sql].include?(%(FROM "#{table}"))
        end
      end
      members = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        expected_household_ids.map { |household_id| report.household(data_source.id, household_id) }
      end
      expect(members.map(&:count)).to all(eq(1))
      counts
    end
  end
end
