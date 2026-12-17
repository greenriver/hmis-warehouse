###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require_relative './shared_context'

RSpec.describe HmisDataQualityTool::Report, 'homeless nights after PH move-in', type: :model do
  include_context 'DQ Tool test setup'

  let!(:client) { create_client_with_warehouse_link }
  let!(:ph_project) { create_project(project_type: 3) }
  let!(:es_project) { create_project(project_type: 0) }
  let!(:nbn_project) { create_project(project_type: 1) }

  def ph_stay(entry: '2022-11-05', move_in: '2022-12-15', exit: '2023-01-15')
    create_enrollment(client: client, project: ph_project, entry_date: entry.to_date, move_in_date: move_in.to_date, exit_date: exit&.to_date)
  end

  def es_stay(entry:, exit:, project: es_project)
    create_enrollment(client: client, project: project, entry_date: entry.to_date, exit_date: exit&.to_date)
  end

  def nbn_stay(bed_nights:)
    nbn = es_stay(entry: '2022-11-01', exit: '2023-02-01', project: nbn_project)
    bed_nights.each { |date| create_bed_night_service(enrollment: nbn, date: date.to_date) }
    nbn
  end

  def expect_overlap(pairs:)
    report = setup_report([ph_project.id, es_project.id, nbn_project.id])
    item = HmisDataQualityTool::Client.find_by(report_id: report.id, client_id: client.id)

    expect(item.overlapping_pre_move_in).to eq(pairs)
    expect(item.overlapping_pre_move_in_details.size).to eq(pairs)
    expect_result(key: :overlapping_pre_move_in_issues, invalid_count: [pairs, 1].min, report: report)
  end

  it 'ignores a shelter stay between PH entry and move-in' do
    ph_stay
    es_stay(entry: '2022-11-01', exit: '2022-11-20')

    expect_overlap(pairs: 0)
  end

  it 'ignores a shelter stay that exits on the move-in date' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-15')

    expect_overlap(pairs: 0)
  end

  it 'flags a shelter stay whose only shared night is the move-in night' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-16')

    expect_overlap(pairs: 1)
  end

  it 'counts one pair for a shelter stay sharing several nights' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-31')

    expect_overlap(pairs: 1)
  end

  it 'ignores a shelter stay that starts on the PH exit date' do
    ph_stay
    es_stay(entry: '2023-01-15', exit: '2023-01-20')

    expect_overlap(pairs: 0)
  end

  it 'flags a shelter stay whose only shared night is the night before PH exit' do
    ph_stay
    es_stay(entry: '2023-01-14', exit: '2023-01-20')

    expect_overlap(pairs: 1)
  end

  it 'flags open enrollments whose only shared night is the last night of the report' do
    ph_stay(move_in: '2023-09-30', exit: nil)
    es_stay(entry: '2023-09-01', exit: nil)

    expect_overlap(pairs: 1)
  end

  it 'counts each shelter stay that overlaps the same night as its own pair' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-16')
    es_stay(entry: '2022-12-02', exit: '2022-12-16')

    expect_overlap(pairs: 2)
  end

  it 'ignores night-by-night bed nights before move-in and on the PH exit date' do
    ph_stay
    nbn_stay(bed_nights: ['2022-12-14', '2023-01-15'])

    expect_overlap(pairs: 0)
  end

  it 'flags night-by-night bed nights on the move-in night and the night before PH exit' do
    ph_stay
    nbn_stay(bed_nights: ['2022-12-15', '2023-01-14'])

    expect_overlap(pairs: 1)
  end

  it 'ignores night-by-night services that are not bed nights' do
    ph_stay
    nbn = nbn_stay(bed_nights: [])
    ['2022-12-20', '2022-12-21'].each do |date|
      create_bed_night_service(enrollment: nbn, date: date.to_date).update!(RecordType: 141)
    end

    expect_overlap(pairs: 0)
  end
end
