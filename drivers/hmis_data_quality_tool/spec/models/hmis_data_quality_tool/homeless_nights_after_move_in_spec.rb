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

  def expect_overlap(nights:, pairs:, flagged:)
    report = setup_report([ph_project.id, es_project.id, nbn_project.id])
    item = HmisDataQualityTool::Client.find_by(report_id: report.id, client_id: client.id)

    expect(item.overlapping_pre_move_in).to eq(nights)
    expect(item.overlapping_pre_move_in_details.size).to eq(pairs)
    expect_result(key: :overlapping_pre_move_in_issues, invalid_count: flagged ? 1 : 0, report: report)
  end

  it 'ignores a shelter stay between PH entry and move-in' do
    ph_stay
    es_stay(entry: '2022-11-01', exit: '2022-11-20')

    expect_overlap(nights: 0, pairs: 0, flagged: false)
  end

  it 'counts overlapping nights, including the move-in night but not the shelter exit night' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-17')

    expect_overlap(nights: 2, pairs: 1, flagged: true)
  end

  it 'flags a single overlapping night' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-16')

    expect_overlap(nights: 1, pairs: 1, flagged: true)
  end

  it 'ignores a shelter stay that starts on the PH exit date' do
    ph_stay
    es_stay(entry: '2023-01-15', exit: '2023-01-20')

    expect_overlap(nights: 0, pairs: 0, flagged: false)
  end

  it 'counts the shelter entry night when the client exits PH the next day' do
    ph_stay
    es_stay(entry: '2023-01-14', exit: '2023-01-20')

    expect_overlap(nights: 1, pairs: 1, flagged: true)
  end

  it 'counts nights through the report end when neither enrollment has an exit' do
    ph_stay(move_in: '2023-09-29', exit: nil)
    es_stay(entry: '2023-09-01', exit: nil)

    expect_overlap(nights: 2, pairs: 1, flagged: true)
  end

  it 'counts a night once when two shelter stays cover it' do
    ph_stay
    es_stay(entry: '2022-12-01', exit: '2022-12-16')
    es_stay(entry: '2022-12-02', exit: '2022-12-16')

    expect_overlap(nights: 1, pairs: 2, flagged: true)
  end

  it 'counts night-by-night bed nights from move-in up to the PH exit date' do
    ph_stay
    nbn = es_stay(entry: '2022-11-01', exit: '2023-02-01', project: nbn_project)
    ['2022-12-14', '2022-12-15', '2023-01-14', '2023-01-15'].each do |date|
      create_bed_night_service(enrollment: nbn, date: date.to_date)
    end

    expect_overlap(nights: 2, pairs: 1, flagged: true)
  end

  it 'ignores night-by-night services that are not bed nights' do
    ph_stay
    nbn = es_stay(entry: '2022-11-01', exit: '2023-02-01', project: nbn_project)
    ['2022-12-20', '2022-12-21'].each do |date|
      create_bed_night_service(enrollment: nbn, date: date.to_date).update!(RecordType: 141)
    end

    expect_overlap(nights: 0, pairs: 0, flagged: false)
  end
end
