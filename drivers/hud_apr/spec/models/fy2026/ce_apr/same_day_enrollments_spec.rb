###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

# Rebuilding service history replaces an enrollment's rows with new ones, so they land last in the
# table. Which of several enrollments the CE APR uses must not depend on that order.
RSpec.describe HudApr::Generators::CeApr::Fy2026::QuestionTen, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:es_project_type) { HudHelper.util('2026').project_type_number_from_code(:es_entry_exit).first }
  let!(:project) { create_ce_project }
  let!(:other_project) { create_ce_project }
  let!(:client) { create_client_with_warehouse_link(dob: Date.new(1985, 1, 1)) }
  let(:entry_date) { Date.new(2025, 11, 1) }
  let(:exit_date) { Date.new(2026, 1, 15) }
  let(:assessment_date) { Date.new(2025, 12, 1) }

  def create_ce_project
    project = create_project(project_type: es_project_type)
    create(:hud_ce_participation, data_source: project.data_source, ProjectID: project.ProjectID, CEParticipationStatusStartDate: Date.new(2024, 1, 1))
    project
  end

  def create_ce_record(factory, enrollment, **attributes)
    create(factory, data_source: enrollment.data_source, EnrollmentID: enrollment.EnrollmentID, PersonalID: enrollment.PersonalID, **attributes)
  end

  # Every tied enrollment spans the assessment date, or the report drops it
  def create_spanning_enrollment(project:, client: self.client, entry_date: self.entry_date, **options)
    create_enrollment(client: client, project: project, entry_date: entry_date, exit_date: exit_date, **options)
  end

  def rebuild(enrollment)
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(enrollment.id).create_service_history!(true)
  end

  # A new report, generator and question each time: the question memoizes its household lookups
  def run_report
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: Date.new(2025, 10, 1),
      end: Date.new(2026, 9, 30),
      coc_codes: ['MA-500'],
      enforce_one_year_range: false,
    )
    filter.update(project_ids: [project.id, other_project.id])
    report = HudReports::ReportInstance.from_filter(
      filter,
      HudApr::Generators::CeApr::Fy2026::Generator.title,
      build_for_questions: ['Question 10'],
    )
    report.update!(question_names: ['Question 10'], started_at: Time.current)
    generator = HudApr::Generators::CeApr::Fy2026::Generator.new(report)
    described_class.new(generator, report).run_question!
    HudApr::Fy2020::AprClient.where(report_instance_id: report.id)
  end

  # Runs the report, then again after each enrollment is rebuilt in turn, so each lands last once
  def picks_across_rebuilds(enrollments, for_client: client)
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
    picks = [run_report.where(client_id: for_client.id).pluck(:source_enrollment_id)]
    enrollments.each do |enrollment|
      rebuild(enrollment)
      picks << run_report.where(client_id: for_client.id).pluck(:source_enrollment_id)
    end
    picks
  end

  context 'when a client has two enrollments assessed the same day' do
    let!(:first_enrollment) { create_spanning_enrollment(project: project) }
    let!(:second_enrollment) { create_spanning_enrollment(project: other_project) }

    before do
      create_ce_record(:hud_assessment, first_enrollment, AssessmentDate: assessment_date)
      create_ce_record(:hud_assessment, second_enrollment, AssessmentDate: assessment_date)
    end

    it 'reports the same enrollment after each enrollment is rebuilt' do
      expect(picks_across_rebuilds([second_enrollment, first_enrollment])).to eq([[first_enrollment.id]] * 3)
    end
  end

  context 'when a client has no assessed household and two enrollments starting the same day' do
    let!(:first_enrollment) { create_spanning_enrollment(project: project) }
    let!(:second_enrollment) { create_spanning_enrollment(project: other_project) }

    before do
      create_ce_record(:hud_event, first_enrollment, EventDate: Date.new(2025, 12, 15))
      create_ce_record(:hud_event, second_enrollment, EventDate: Date.new(2025, 12, 15))
    end

    it 'reports the same enrollment after each enrollment is rebuilt' do
      expect(picks_across_rebuilds([second_enrollment, first_enrollment])).to eq([[first_enrollment.id]] * 3)
    end
  end

  context 'when a household member of an assessed client has two enrollments starting the same day' do
    let!(:member) { create_client_with_warehouse_link(dob: Date.new(1990, 1, 1)) }
    let!(:head_enrollment) { create_spanning_enrollment(project: project, household_id: 'H1') }
    let!(:first_member_enrollment) { create_spanning_enrollment(project: project, client: member, household_id: 'H1', relationship_to_ho_h: 3) }
    let!(:second_member_enrollment) { create_spanning_enrollment(project: other_project, client: member, household_id: 'H1', relationship_to_ho_h: 3) }

    before do
      create_ce_record(:hud_assessment, head_enrollment, AssessmentDate: assessment_date)
      # The event puts the member in the client universe on their own
      create_ce_record(:hud_event, first_member_enrollment, EventDate: Date.new(2025, 12, 15))
    end

    it 'reports the same enrollment after each enrollment is rebuilt' do
      picks = picks_across_rebuilds([second_member_enrollment, first_member_enrollment], for_client: member)

      expect(picks).to eq([[first_member_enrollment.id]] * 3)
    end
  end

  context 'when a household member has a later-entry enrollment with the higher id' do
    let!(:member) { create_client_with_warehouse_link(dob: Date.new(1990, 1, 1)) }
    let!(:head_enrollment) { create_spanning_enrollment(project: project, household_id: 'H1') }
    let!(:earlier_member_enrollment) { create_spanning_enrollment(project: project, client: member, household_id: 'H1', relationship_to_ho_h: 3) }
    let!(:later_member_enrollment) do
      create_spanning_enrollment(project: other_project, client: member, household_id: 'H1', relationship_to_ho_h: 3, entry_date: Date.new(2025, 11, 15))
    end

    before do
      create_ce_record(:hud_assessment, head_enrollment, AssessmentDate: assessment_date)
      create_ce_record(:hud_event, earlier_member_enrollment, EventDate: Date.new(2025, 12, 15))
    end

    it 'reports the later entry date after each enrollment is rebuilt' do
      picks = picks_across_rebuilds([later_member_enrollment, earlier_member_enrollment], for_client: member)

      expect(picks).to eq([[later_member_enrollment.id]] * 3)
    end
  end

  context 'when one enrollment has two assessments the same day' do
    let!(:enrollment) { create_spanning_enrollment(project: project) }
    let!(:lower_id_assessment) { create_ce_record(:hud_assessment, enrollment, AssessmentDate: assessment_date, AssessmentType: 1) }
    let!(:higher_id_assessment) { create_ce_record(:hud_assessment, enrollment, AssessmentDate: assessment_date, AssessmentType: 2) }

    it 'reports the assessment with the higher id' do
      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

      expect(run_report.pluck(:ce_assessment_type)).to eq([higher_id_assessment.AssessmentType])
    end
  end

  context 'when two enrollments are assessed the same day' do
    let!(:lower_id_enrollment) { create_spanning_enrollment(project: project) }
    let!(:later_entry_enrollment) { create_spanning_enrollment(project: other_project, entry_date: Date.new(2025, 11, 15)) }

    before do
      create_ce_record(:hud_assessment, lower_id_enrollment, AssessmentDate: assessment_date)
      create_ce_record(:hud_assessment, later_entry_enrollment, AssessmentDate: assessment_date)
    end

    it 'reports the later entry date over a lower id' do
      expect(picks_across_rebuilds([later_entry_enrollment, lower_id_enrollment])).to eq([[later_entry_enrollment.id]] * 3)
    end
  end

  context 'when the enrollment with the later assessment has the earlier entry date and the higher id' do
    let!(:earlier_assessed_enrollment) { create_spanning_enrollment(project: project, entry_date: Date.new(2025, 11, 15)) }
    let!(:later_assessed_enrollment) { create_spanning_enrollment(project: other_project) }

    before do
      create_ce_record(:hud_assessment, earlier_assessed_enrollment, AssessmentDate: assessment_date)
      create_ce_record(:hud_assessment, later_assessed_enrollment, AssessmentDate: Date.new(2025, 12, 15))
    end

    it 'reports the enrollment with the later assessment' do
      picks = picks_across_rebuilds([later_assessed_enrollment, earlier_assessed_enrollment])

      expect(picks).to eq([[later_assessed_enrollment.id]] * 3)
    end
  end
end
