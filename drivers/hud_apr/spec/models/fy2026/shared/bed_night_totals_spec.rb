###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

RSpec.describe HudApr::Generators::Apr::Fy2026::QuestionTwentyTwo, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:report_end) { Date.new(2026, 9, 30) }
  let(:es_nbn) { HudHelper.util('2026').project_type_number_from_code(:es_nbn).first }
  let(:es_entry_exit) { HudHelper.util('2026').project_type_number_from_code(:es_entry_exit).first }
  let(:project) { create_project(project_type: es_nbn) }
  let(:client) { create_client_with_warehouse_link }

  def enroll(entry_date:, exit_date: nil, nights: [], in_project: project)
    enrollment = create_enrollment(client: client, project: in_project, entry_date: entry_date, exit_date: exit_date)
    nights.each { |date| create_bed_night_service(enrollment: enrollment, date: date) }
    enrollment
  end

  def rebuild_service_history
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  def entry_row_for(enrollment)
    GrdaWarehouse::ServiceHistoryEnrollment.entry.
      find_by!(data_source_id: enrollment.data_source_id, enrollment_group_id: enrollment.EnrollmentID)
  end

  # [first_date_in_program, bed_nights] for each client the report saved
  def saved_bed_nights(in_project: project)
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: Date.new(2025, 10, 1),
      end: report_end,
      coc_codes: ['MA-500'],
      enforce_one_year_range: false,
    )
    filter.update(project_ids: [in_project.id])
    report = HudReports::ReportInstance.from_filter(
      filter,
      HudApr::Generators::Apr::Fy2026::Generator.title,
      build_for_questions: ['Question 22'],
    )
    report.update!(question_names: ['Question 22'], started_at: Time.current)
    described_class.new(HudApr::Generators::Apr::Fy2026::Generator.new(report), report).run_question!
    HudApr::Fy2020::AprClient.where(report_instance_id: report.id).pluck(:first_date_in_program, :bed_nights)
  end

  it 'counts nights from the entry date up to, but not including, the exit date' do
    entry_date = Date.new(2025, 9, 20)
    # An earlier enrollment in the batch, so the batch's first entry date isn't this enrollment's
    enroll(entry_date: Date.new(2025, 8, 1), exit_date: Date.new(2025, 10, 5))
    enrollment = enroll(
      entry_date: entry_date,
      exit_date: Date.new(2025, 12, 10),
      nights: [entry_date, Date.new(2025, 11, 5), Date.new(2025, 12, 9), Date.new(2025, 12, 10)],
    )
    rebuild_service_history
    # A rebuild never creates a night before entry, so copy one in
    entry_row = entry_row_for(enrollment)
    entry_night = entry_row.service_history_services.find_by!(date: entry_date)
    GrdaWarehouse::ServiceHistoryService.create!(entry_night.attributes.except('id').merge('date' => entry_date - 1.day))
    # Guard: the nights that must not count are there to be counted
    expect(entry_row.service_history_services.pluck(:date)).to include(entry_date - 1.day, Date.new(2025, 12, 10))

    expect(saved_bed_nights).to eq([[entry_date, 3]])
  end

  it 'counts only bed night services' do
    entry_date = Date.new(2025, 11, 1)
    enrollment = enroll(entry_date: entry_date, nights: [Date.new(2025, 11, 2)])
    rebuild_service_history
    bed_night = entry_row_for(enrollment).service_history_services.find_by!(date: Date.new(2025, 11, 2))
    GrdaWarehouse::ServiceHistoryService.create!(
      bed_night.attributes.except('id').merge(
        'date' => Date.new(2025, 11, 3),
        'service_type' => HudHelper.util('2026').record_type('PATH Service', true),
      ),
    )

    expect(saved_bed_nights).to eq([[entry_date, 1]])
  end

  it 'counts the same nights around the report end date as ServiceHistoryEnrollment#bed_nights' do
    entry_date = Date.new(2026, 9, 1)
    enrollment = enroll(
      entry_date: entry_date,
      nights: [Date.new(2026, 9, 15), report_end, report_end + 1.day, report_end + 2.days],
    )
    # An open enrollment's service history is built only as far as today
    travel_to(Date.new(2026, 12, 1)) { rebuild_service_history }
    entry_row = entry_row_for(enrollment)
    expect(entry_row.service_history_services.count).to eq(4)
    expect(entry_row.bed_nights(end_date: report_end)).to eq(3)

    expect(saved_bed_nights).to eq([[entry_date, 3]])
  end

  it 'saves 0 for an enrollment that exited during the report period without a bed night' do
    enroll(entry_date: Date.new(2025, 11, 1), exit_date: Date.new(2025, 11, 10))
    rebuild_service_history

    expect(saved_bed_nights).to eq([[Date.new(2025, 11, 1), 0]])
  end

  it 'counts only the reported enrollment when the client has two' do
    enroll(
      entry_date: Date.new(2025, 11, 1),
      exit_date: Date.new(2025, 12, 1),
      nights: [Date.new(2025, 11, 2), Date.new(2025, 11, 3), Date.new(2025, 11, 4)],
    )
    enroll(entry_date: Date.new(2026, 2, 1), nights: [Date.new(2026, 2, 2)])
    rebuild_service_history

    expect(saved_bed_nights).to eq([[Date.new(2026, 2, 1), 1]])
  end

  it 'saves the days from entry to exit for an entry/exit shelter' do
    entry_exit_project = create_project(project_type: es_entry_exit)
    enroll(entry_date: Date.new(2025, 11, 1), exit_date: Date.new(2025, 11, 11), in_project: entry_exit_project)
    rebuild_service_history

    expect(saved_bed_nights(in_project: entry_exit_project)).to eq([[Date.new(2025, 11, 1), 10]])
  end
end
