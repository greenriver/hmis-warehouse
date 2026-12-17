###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../../../../spec/shared_contexts/hud_enrollment_builders'

RSpec.describe HudApr::Generators::Apr::Fy2026::QuestionSeven, type: :model, exclude_fixpoints: true do
  include_context 'HUD enrollment builders'

  let(:es_entry_exit) { HudHelper.util('2026').project_type_number_from_code(:es_entry_exit).first }
  let!(:project) { create_project(project_type: es_entry_exit) }
  let!(:other_project) { create_project(project_type: es_entry_exit) }
  let!(:client) { create_client_with_warehouse_link }

  before do
    create_enrollment(client: client, project: project, entry_date: Date.new(2025, 12, 1))
    create_enrollment(client: client, project: other_project, entry_date: Date.new(2026, 2, 1))
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  def run_report(project_ids:)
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
      HudApr::Generators::Apr::Fy2026::Generator.title,
      build_for_questions: ['Question 7'],
    )
    report.update!(question_names: ['Question 7'], started_at: Time.current, project_ids: project_ids)
    generator = HudApr::Generators::Apr::Fy2026::Generator.new(report)
    described_class.new(generator, report).run_question!
    HudApr::Fy2020::AprClient.where(report_instance_id: report.id)
  end

  it 'includes the enrollments of the report projects' do
    expect(run_report(project_ids: [project.id]).pluck(:destination_client_id)).to eq([client.destination_client.id])
  end

  it 'reports a client in the report project on that project\'s enrollment, not another project\'s' do
    expect(run_report(project_ids: [project.id]).pluck(:project_id)).to eq([project.id])
  end

  it 'includes no enrollments when the report has no projects' do
    expect(run_report(project_ids: [])).to be_empty
  end
end
