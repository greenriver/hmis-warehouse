###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

# Method 2 Active Clients by Date of Service: a night-by-night enrollment is in the universe when it
# has a bed night in the report range or exits in the report range. These clients have no bed night
# in the range, so only the exit check can include them.
RSpec.describe HudApr::Generators::Apr::Fy2026::QuestionSeven, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:report_start) { Date.new(2025, 10, 1) }
  let(:report_end) { Date.new(2026, 9, 30) }
  let(:es_nbn) { HudHelper.util('2026').project_type_number_from_code(:es_nbn).first }
  let!(:project) { create_project(project_type: es_nbn) }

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
      HudApr::Generators::Apr::Fy2026::Generator.title,
      build_for_questions: ['Question 7'],
    )
    report.update!(question_names: ['Question 7'], started_at: Time.current)
    report
  end

  # Entered before the report range, with the only bed night also before it
  def create_nbn_client(exit_date:)
    client = create_client_with_warehouse_link
    enrollment = create_enrollment(
      client: client,
      project: project,
      entry_date: report_start - 30.days,
      exit_date: exit_date,
    )
    create_bed_night_service(enrollment: enrollment, date: report_start - 15.days)
    client
  end

  def report_client_ids
    HudApr::Fy2020::AprClient.where(report_instance_id: report.id).pluck(:destination_client_id)
  end

  it 'includes night-by-night clients who exit in the report range and excludes those who do not' do
    exited_on_start = create_nbn_client(exit_date: report_start)
    exited_on_end = create_nbn_client(exit_date: report_end)
    still_enrolled = create_nbn_client(exit_date: nil)
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

    generator = HudApr::Generators::Apr::Fy2026::Generator.new(report)
    described_class.new(generator, report).run_question!

    expected_ids = [exited_on_start, exited_on_end].map { |client| client.destination_client.id }
    expect(report_client_ids).to match_array(expected_ids)
    expect(report_client_ids).not_to include(still_enrolled.destination_client.id)
  end
end
