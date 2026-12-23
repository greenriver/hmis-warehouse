###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require_relative './shared_context'

RSpec.describe HmisDataQualityTool::Report, 'overlapping night-by-night stays', type: :model do
  include_context 'DQ Tool test setup'

  let!(:client) { create_client_with_warehouse_link }
  let!(:nbn_project) { create_project(project_type: 1) }
  let!(:other_nbn_project) { create_project(project_type: 1) }
  let!(:es_project) { create_project(project_type: 0) }

  def stay(project:, entry: '2022-12-01', exit: '2022-12-31', bed_nights: [])
    enrollment = create_enrollment(client: client, project: project, entry_date: entry.to_date, exit_date: exit.to_date)
    bed_nights.each { |date| create_bed_night_service(enrollment: enrollment, date: date.to_date) }
    enrollment
  end

  def expect_overlap(pairs:)
    report = setup_report([nbn_project.id, other_nbn_project.id, es_project.id])
    item = HmisDataQualityTool::Client.find_by(report_id: report.id, client_id: client.id)

    expect(item.overlapping_nbn).to eq(pairs)
    expect(item.overlapping_nbn_details.size).to eq(pairs)
    expect_result(key: :overlapping_nbn_issues, invalid_count: [pairs, 1].min, report: report)
  end

  it 'flags bed nights at two shelters on the same date in the middle of both stays' do
    stay(project: nbn_project, bed_nights: ['2022-12-10', '2022-12-11'])
    stay(project: other_nbn_project, bed_nights: ['2022-12-11', '2022-12-12'])

    expect_overlap(pairs: 1)
  end

  it 'counts one pair when two shelters share several bed nights' do
    stay(project: nbn_project, bed_nights: ['2022-12-10', '2022-12-11', '2022-12-12'])
    stay(project: other_nbn_project, bed_nights: ['2022-12-10', '2022-12-11', '2022-12-12'])

    expect_overlap(pairs: 1)
  end

  it 'counts each enrollment paired with the night-by-night stay' do
    stay(project: nbn_project, bed_nights: ['2022-12-10'])
    stay(project: other_nbn_project, bed_nights: ['2022-12-10'])
    stay(project: es_project, entry: '2022-12-10', exit: '2022-12-12')

    expect_overlap(pairs: 3)
  end

  it 'ignores overlapping enrollments with no bed night on the same date' do
    stay(project: nbn_project, bed_nights: ['2022-12-10'])
    stay(project: other_nbn_project, bed_nights: ['2022-12-11'])

    expect_overlap(pairs: 0)
  end

  it 'ignores two bed nights recorded on the same date in one enrollment' do
    stay(project: nbn_project, bed_nights: ['2022-12-10', '2022-12-10'])
    stay(project: other_nbn_project, bed_nights: ['2022-12-11'])

    expect_overlap(pairs: 0)
  end

  it 'flags a single bed night during an entry/exit shelter stay' do
    stay(project: nbn_project, bed_nights: ['2022-12-10'])
    stay(project: es_project, entry: '2022-12-10', exit: '2022-12-12')

    expect_overlap(pairs: 1)
  end

  it 'ignores a bed night on the date the client exits an entry/exit shelter' do
    stay(project: nbn_project, bed_nights: ['2022-12-10'])
    stay(project: es_project, entry: '2022-12-05', exit: '2022-12-10')

    expect_overlap(pairs: 0)
  end

  it 'ignores a bed night on the date the client exits the night-by-night shelter' do
    stay(project: nbn_project, entry: '2022-12-01', exit: '2022-12-10', bed_nights: ['2022-12-10'])
    stay(project: es_project, entry: '2022-12-10', exit: '2022-12-12')

    expect_overlap(pairs: 0)
  end
end
