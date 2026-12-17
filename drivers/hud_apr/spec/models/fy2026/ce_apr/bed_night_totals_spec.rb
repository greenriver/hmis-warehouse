###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

# The CE APR reports a client from the enrollment their latest CE assessment falls in, which may not be
# the last one loaded for them.
RSpec.describe HudApr::Generators::CeApr::Fy2026::QuestionSeven, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:es_nbn) { HudHelper.util('2026').project_type_number_from_code(:es_nbn).first }
  let(:project) do
    create_project(project_type: es_nbn).tap do |project|
      create(
        :hud_ce_participation,
        data_source: project.data_source,
        ProjectID: project.ProjectID,
        CEParticipationStatusStartDate: Date.new(2024, 1, 1),
      )
    end
  end
  let(:client) { create_client_with_warehouse_link }

  let(:report) do
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: Date.new(2025, 10, 1),
      end: Date.new(2026, 9, 30),
      coc_codes: ['MA-500'],
      enforce_one_year_range: false,
    )
    filter.update(project_ids: [project.id])
    report = HudReports::ReportInstance.from_filter(
      filter,
      HudApr::Generators::CeApr::Fy2026::Generator.title,
      build_for_questions: ['Question 7'],
    )
    report.update!(question_names: ['Question 7'], started_at: Time.current)
    report
  end

  def enroll_with_assessment(entry_date:, assessment_date:, nights:, exit_date: nil)
    enrollment = create_enrollment(client: client, project: project, entry_date: entry_date, exit_date: exit_date)
    nights.each { |date| create_bed_night_service(enrollment: enrollment, date: date) }
    create(
      :hud_assessment,
      data_source: enrollment.data_source,
      EnrollmentID: enrollment.EnrollmentID,
      PersonalID: enrollment.PersonalID,
      AssessmentDate: assessment_date,
    )
  end

  it 'saves the bed nights of the enrollment the latest assessment falls in' do
    enroll_with_assessment(
      entry_date: Date.new(2025, 11, 1),
      assessment_date: Date.new(2025, 12, 1),
      nights: [Date.new(2025, 11, 2), Date.new(2025, 11, 3), Date.new(2025, 11, 4)],
    )
    # Assessed after its exit, so this assessment falls only in the open enrollment above
    enroll_with_assessment(
      entry_date: Date.new(2026, 1, 10),
      exit_date: Date.new(2026, 1, 20),
      assessment_date: Date.new(2026, 2, 5),
      nights: [Date.new(2026, 1, 11)],
    )
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

    described_class.new(HudApr::Generators::CeApr::Fy2026::Generator.new(report), report).run_question!

    saved = HudApr::Fy2020::AprClient.where(report_instance_id: report.id).pluck(:first_date_in_program, :bed_nights)
    expect(saved).to eq([[Date.new(2025, 11, 1), 3]])
  end
end
