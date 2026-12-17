###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'hud_pit_context'

RSpec.describe HudPit::Generators::Pit::Fy2025::Base, type: :model do
  include_context 'HUD pit context'

  let(:es_project) { create_project(project_type: 0) }
  let(:question) { HudPit::Generators::Pit::Fy2025::Adults::QUESTION_NUMBER }

  let(:other_es_project) { create_project(project_type: 0) }

  before do
    client = create_client_with_warehouse_link
    create_enrollment(client: client, project: es_project, entry_date: pit_date - 1.day, relationship_to_ho_h: rel_hoh)
    create_enrollment(client: client, project: other_es_project, entry_date: pit_date, relationship_to_ho_h: rel_hoh)
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
  end

  def pit_clients_for(project_ids:)
    klass = HudPit::Generators::Pit::Fy2025::Generator
    report = ::HudReports::ReportInstance.from_filter(
      ::Filters::HudFilterBase.new(filter_params),
      klass.title,
      build_for_questions: [question],
    )
    report.update!(project_ids: project_ids, question_names: [question])
    klass.new(report).run!
    HudPit::Fy2025::PitClient.where(report_instance_id: report.id)
  end

  it 'includes the enrollments of the report projects' do
    expect(pit_clients_for(project_ids: [es_project.id]).count).to eq(1)
  end

  it 'reports a client in the report project on that project\'s enrollment, not another project\'s' do
    expect(pit_clients_for(project_ids: [es_project.id]).pluck(:project_id)).to eq([es_project.id])
  end

  it 'includes no enrollments when the report has no projects' do
    expect(pit_clients_for(project_ids: []).count).to eq(0)
  end
end
