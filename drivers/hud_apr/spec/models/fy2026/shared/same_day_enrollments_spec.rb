###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

# Rebuilding service history replaces an enrollment's rows with new ones, so they land last in the
# table. Which of two same-day enrollments a report uses must not depend on that order.
RSpec.describe HudApr::Generators::Apr::Fy2026::QuestionSeven, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:es_entry_exit) { HudHelper.util('2026').project_type_number_from_code(:es_entry_exit).first }
  let!(:project) { create_project(project_type: es_entry_exit) }
  let!(:other_project) { create_project(project_type: es_entry_exit) }
  let!(:client) { create_client_with_warehouse_link }
  let(:same_day) { Date.new(2025, 12, 1) }

  def rebuild(enrollment)
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(enrollment.id).create_service_history!(true)
  end

  def build_all_service_history
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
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
      HudApr::Generators::Apr::Fy2026::Generator.title,
      build_for_questions: ['Question 7'],
    )
    report.update!(question_names: ['Question 7'], started_at: Time.current)
    generator = HudApr::Generators::Apr::Fy2026::Generator.new(report)
    described_class.new(generator, report).run_question!
    HudApr::Fy2020::AprClient.where(report_instance_id: report.id)
  end

  # Runs the report, then again after each enrollment is rebuilt in turn, so each lands last once
  def results_across_rebuilds(enrollments)
    results = [yield(run_report)]
    enrollments.each do |enrollment|
      rebuild(enrollment)
      results << yield(run_report)
    end
    results
  end

  def entry_row_ids
    GrdaWarehouse::ServiceHistoryEnrollment.entry.order(:id).pluck(:enrollment_group_id)
  end

  context 'when a client has two enrollments starting the same day' do
    let!(:open_enrollment) { create_enrollment(client: client, project: project, entry_date: same_day) }
    let!(:exited_enrollment) { create_enrollment(client: client, project: other_project, entry_date: same_day, exit_date: Date.new(2026, 1, 15)) }

    before { build_all_service_history }

    it 'reports the same enrollment after each enrollment is rebuilt' do
      picks = results_across_rebuilds([exited_enrollment, open_enrollment]) do |apr_clients|
        apr_clients.pluck(:source_enrollment_id)
      end

      expect(picks).to eq([[open_enrollment.id]] * 3)
    end

    it 'puts each rebuilt enrollment last in service history' do
      order_after = [exited_enrollment, open_enrollment].map do |enrollment|
        rebuild(enrollment)
        entry_row_ids.last
      end

      expect(order_after).to eq([exited_enrollment.EnrollmentID, open_enrollment.EnrollmentID])
    end
  end

  context 'when the later-created enrollment starts later' do
    let!(:earlier_enrollment) { create_enrollment(client: client, project: project, entry_date: same_day) }
    let!(:later_enrollment) { create_enrollment(client: client, project: other_project, entry_date: Date.new(2026, 2, 1)) }

    before { build_all_service_history }

    it 'reports the later entry date over a lower enrollment id' do
      picks = results_across_rebuilds([later_enrollment, earlier_enrollment]) do |apr_clients|
        apr_clients.pluck(:source_enrollment_id)
      end

      expect(picks).to eq([[later_enrollment.id]] * 3)
    end
  end

  context 'when a household has two head of household enrollments starting the same day' do
    let!(:first_head_enrollment) do
      create_enrollment(client: client, project: project, entry_date: same_day, household_id: 'H1', move_in_date: Date.new(2026, 1, 10))
    end
    let!(:second_head_enrollment) do
      create_enrollment(client: client, project: project, entry_date: same_day, household_id: 'H1', move_in_date: Date.new(2026, 2, 20))
    end

    before { build_all_service_history }

    it 'uses the same head of household after each head of household is rebuilt' do
      move_in_dates = results_across_rebuilds([second_head_enrollment, first_head_enrollment]) do |apr_clients|
        apr_clients.pluck(:hoh_move_in_date)
      end

      expect(move_in_dates).to eq([[Date.new(2026, 1, 10)]] * 3)
    end
  end
end
