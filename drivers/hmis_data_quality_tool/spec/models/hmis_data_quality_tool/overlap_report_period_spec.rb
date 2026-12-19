###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require_relative './shared_context'

# The report period is 2022-10-01 through 2023-09-30
RSpec.describe HmisDataQualityTool::Report, 'overlaps limited to the report period', type: :model do
  include_context 'DQ Tool test setup'

  let!(:client) { create_client_with_warehouse_link }

  def stay(type, entry:, exit:, move_in: nil, bed_nights: [])
    project = create_project(project_type: type)
    enrollment = create_enrollment(client: client, project: project, entry_date: entry.to_date, exit_date: exit&.to_date, move_in_date: move_in&.to_date)
    bed_nights.each { |date| create_bed_night_service(enrollment: enrollment, date: date.to_date) }
    project
  end

  def expect_overlap(projects, column:, count:)
    report = setup_report(projects.map(&:id))
    item = HmisDataQualityTool::Client.find_by(report_id: report.id, client_id: client.id)

    expect(item.public_send(column)).to eq(count)
    expect(item.public_send("#{column}_details").size).to eq([count, 1].min)
    expect_result(key: "#{column}_issues", invalid_count: [count, 1].min, report: report)
  end

  describe 'moved-in PH' do
    it 'ignores enrollments that both move in after the period' do
      projects = [
        stay(3, entry: '2023-09-01', move_in: '2023-11-01', exit: '2024-03-01'),
        stay(3, entry: '2023-09-10', move_in: '2023-12-01', exit: '2024-04-01'),
      ]

      expect_overlap(projects, column: :overlapping_post_move_in, count: 0)
    end

    it 'flags enrollments whose only shared night in the period is its last' do
      projects = [
        stay(3, entry: '2023-09-01', move_in: '2023-09-01', exit: '2024-03-01'),
        stay(3, entry: '2023-09-10', move_in: '2023-09-30', exit: '2024-04-01'),
      ]

      expect_overlap(projects, column: :overlapping_post_move_in, count: 1)
    end
  end

  describe 'entry/exit shelters' do
    it 'flags stays whose only shared night in the period is its first' do
      projects = [
        stay(0, entry: '2022-08-01', exit: '2022-10-02'),
        stay(0, entry: '2022-08-15', exit: '2022-11-01'),
      ]

      expect_overlap(projects, column: :overlapping_entry_exit, count: 1)
    end

    it 'flags open stays that share only the last night of the period' do
      projects = [
        stay(0, entry: '2023-09-01', exit: nil),
        stay(0, entry: '2023-09-30', exit: nil),
      ]

      expect_overlap(projects, column: :overlapping_entry_exit, count: 1)
    end

    it 'ignores a stay that starts on the exit date of another' do
      projects = [
        stay(0, entry: '2022-11-01', exit: '2022-11-10'),
        stay(0, entry: '2022-11-10', exit: '2022-11-20'),
      ]

      expect_overlap(projects, column: :overlapping_entry_exit, count: 0)
    end
  end

  describe 'night-by-night shelters' do
    it 'flags shared bed nights on the first and last nights of the period' do
      dates = ['2022-10-01', '2023-09-30']
      projects = Array.new(2) { stay(1, entry: '2022-09-01', exit: '2023-11-01', bed_nights: dates) }

      expect_overlap(projects, column: :overlapping_nbn, count: 1)
    end

    it 'ignores shared bed nights just before and just after the period' do
      dates = ['2022-09-30', '2023-10-01']
      projects = Array.new(2) { stay(1, entry: '2022-09-01', exit: '2023-11-01', bed_nights: dates) }

      expect_overlap(projects, column: :overlapping_nbn, count: 0)
    end
  end

  describe 'homeless nights after PH move-in' do
    it 'flags a shelter stay whose only night in the period is the first' do
      projects = [
        stay(3, entry: '2022-08-01', move_in: '2022-08-01', exit: '2022-11-01'),
        stay(0, entry: '2022-08-01', exit: '2022-10-02'),
      ]

      expect_overlap(projects, column: :overlapping_pre_move_in, count: 1)
    end

    it 'ignores a shelter stay whose nights all fall before the period' do
      projects = [
        stay(3, entry: '2022-08-01', move_in: '2022-08-01', exit: '2022-11-01'),
        stay(0, entry: '2022-08-01', exit: '2022-10-01'),
      ]

      expect_overlap(projects, column: :overlapping_pre_move_in, count: 0)
    end

    it 'ignores a night-by-night bed night before the period' do
      projects = [
        stay(3, entry: '2022-08-01', move_in: '2022-08-01', exit: '2022-11-01'),
        stay(1, entry: '2022-08-01', exit: '2022-11-01', bed_nights: ['2022-09-30']),
      ]

      expect_overlap(projects, column: :overlapping_pre_move_in, count: 0)
    end
  end
end
