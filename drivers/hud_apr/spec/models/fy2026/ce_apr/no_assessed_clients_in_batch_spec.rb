###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

RSpec.describe 'FY2026 CE APR batch without assessed clients', type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:es_project_type) { HudHelper.util('2026').project_type_number_from_code(:es_entry_exit).first }
  let(:report_start) { Date.new(2025, 10, 1) }
  let(:report_end) { Date.new(2026, 9, 30) }
  let(:question) { 'Question 7' }

  let(:report) do
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: report_start,
      end: report_end,
      coc_codes: ['MA-500'],
      enforce_one_year_range: false,
    )
    filter.update(project_ids: [project.id])
    report = HudReports::ReportInstance.from_filter(
      filter,
      HudApr::Generators::CeApr::Fy2026::Generator.title,
      build_for_questions: [question],
    )
    report.update!(question_names: [question], started_at: Time.current)
    report
  end
  let(:generator) { HudApr::Generators::CeApr::Fy2026::Generator.new(report) }
  let(:question_instance) { HudApr::Generators::CeApr::Fy2026::QuestionSeven.new(generator, report) }

  let!(:project) { create_ce_project }

  # In the client universe because of a CE event, with no CE assessment
  let!(:event_client) { create_client_with_warehouse_link(dob: Date.new(1990, 1, 1)) }
  let!(:event_enrollment) do
    create_enrollment(client: event_client, project: project, entry_date: Date.new(2025, 11, 1), household_id: 'H-EVENT')
  end

  before do
    create_ce_record(:hud_event, event_enrollment, EventDate: Date.new(2025, 12, 15))
  end

  def create_ce_project
    project = create_project(project_type: es_project_type)
    create(
      :hud_ce_participation,
      data_source: project.data_source,
      ProjectID: project.ProjectID,
      CEParticipationStatusStartDate: Date.new(2024, 1, 1),
    )
    project
  end

  def create_ce_record(factory, enrollment, **attributes)
    create(factory, data_source: enrollment.data_source, EnrollmentID: enrollment.EnrollmentID, PersonalID: enrollment.PersonalID, **attributes)
  end

  def destination_id(source_client)
    GrdaWarehouse::WarehouseClient.find_by!(source_id: source_client.id).destination_id
  end

  def rebuild_service_history
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  def enrollment_ids_by_client(batch)
    clients = question_instance.send(:clients_with_enrollments, batch)
    clients.transform_values { |enrollments| enrollments.map(&:enrollment_group_id) }
  end

  context 'when no client in the batch has a CE assessment' do
    it 'includes the event-only client in the client universe' do
      rebuild_service_history

      expect(generator.client_scope.pluck(:id)).to contain_exactly(destination_id(event_client))
    end

    it 'runs the question without error' do
      rebuild_service_history

      expect { question_instance.run_question! }.not_to raise_error
    end

    it 'loads the event-only client through the non-household lookup' do
      rebuild_service_history
      batch = generator.client_scope.to_a

      expect(enrollment_ids_by_client(batch)).to eq(destination_id(event_client) => [event_enrollment.EnrollmentID])
    end
  end

  context 'when the batch also has an assessed client from an unrelated household' do
    let!(:assessed_client) { create_client_with_warehouse_link(dob: Date.new(1985, 1, 1)) }
    let!(:assessed_enrollment) do
      create_enrollment(client: assessed_client, project: project, entry_date: Date.new(2025, 11, 1), household_id: 'H-ASSESSED')
    end

    before do
      create_ce_record(:hud_assessment, assessed_enrollment, AssessmentDate: Date.new(2025, 12, 1))
    end

    it 'loads both clients with their own enrollments' do
      rebuild_service_history
      batch = generator.client_scope.to_a

      expect(enrollment_ids_by_client(batch)).to eq(
        destination_id(assessed_client) => [assessed_enrollment.EnrollmentID],
        destination_id(event_client) => [event_enrollment.EnrollmentID],
      )
    end
  end
end
