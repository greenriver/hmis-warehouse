###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

# 9014 item 5. Each batch's service history reads run in one REPEATABLE READ snapshot, so a service
# history rebuild that commits partway through a batch can't drop a night-by-night client.
#
# with_service_history_snapshot skips isolation when a transaction is already open, so transactional
# specs never take the REPEATABLE READ branch. This spec turns off transactional tests to run it,
# and clears the warehouse afterwards.
RSpec.describe HudApr::Generators::Apr::Fy2026::QuestionSeven, type: :model, exclude_fixpoints: true do
  self.use_transactional_tests = false

  include_context 'HUD enrollment builders'

  after do
    cleanup_test_environment
    # cleanup_test_environment truncates the system access groups that before(:suite) created
    AccessGroup.maintain_system_groups
  end

  def build_report(project_ids)
    filter = Filters::HudFilterBase.new(
      user: User.setup_system_user,
      start: Date.new(2025, 10, 1),
      end: Date.new(2026, 9, 30),
      coc_codes: ['MA-500'],
      enforce_one_year_range: false,
    )
    filter.update(project_ids: project_ids)
    report = HudReports::ReportInstance.from_filter(
      filter,
      HudApr::Generators::Apr::Fy2026::Generator.title,
      build_for_questions: ['Question 7'],
    )
    report.update!(question_names: ['Question 7'], started_at: Time.current)
    report
  end

  it 'runs the night-by-night service check and both bed-night lookups in one REPEATABLE READ snapshot' do
    project = create_project(project_type: HudHelper.util('2026').project_type_number_from_code(:es_nbn).first)
    client = create_client_with_warehouse_link
    enrollment = create_enrollment(client: client, project: project, entry_date: Date.new(2025, 12, 1))
    create_bed_night_service(enrollment: enrollment, date: Date.new(2026, 1, 28))
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

    report = build_report([project.id])
    question = described_class.new(HudApr::Generators::Apr::Fy2026::Generator.new(report), report)
    isolation_levels = Set.new
    # now() is the transaction's start time, so reads in one snapshot share it
    snapshots = Hash.new { |starts, method_name| starts[method_name] = Set.new }
    # The service check runs in both the household pass and the report client pass; the bed-night
    # lookups run only in the latter, so recording all three covers each wrapper
    [:with_active_service, :pit_bed_nights_for, :bed_night_totals_for].each do |method_name|
      allow(question).to receive(method_name).and_wrap_original do |original, enrollments|
        isolation_level, started_at = GrdaWarehouseBase.connection.select_rows("SELECT current_setting('transaction_isolation'), now()::text").first
        isolation_levels << isolation_level
        snapshots[method_name] << started_at
        original.call(enrollments)
      end
    end

    question.run_question!

    expect(isolation_levels).to eq(Set['repeatable read'])
    expect(snapshots[:bed_night_totals_for].size).to eq(1)
    expect(snapshots[:pit_bed_nights_for]).to eq(snapshots[:bed_night_totals_for])
    expect(snapshots[:with_active_service]).to be_superset(snapshots[:bed_night_totals_for])
  end
end
