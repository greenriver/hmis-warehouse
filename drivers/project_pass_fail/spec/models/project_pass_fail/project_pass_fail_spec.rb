###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProjectPassFail::ProjectPassFail, type: :model do
  let(:data_source) { create(:grda_warehouse_data_source) }
  let(:hud_project) { create(:hud_project, data_source: data_source) }
  let(:selected_coc_code) { 'XX-500' }
  let(:project_coc_code) { 'XX-501' }
  let(:filter_options) { {} }
  # The system user can choose any CoC code that appears on a ProjectCoC.
  let(:report) do
    described_class.create!(
      user_id: User.system_user.id,
      options: { 'filters' => { 'start' => '2024-01-01', 'end' => '2024-12-31', **filter_options } },
    )
  end
  let(:pf_project) { ProjectPassFail::Project.create!(project_pass_fail: report, project: hud_project, available_beds: 10) }

  before do
    create(:hud_project_coc, data_source: data_source, ProjectID: hud_project.ProjectID, CoCCode: project_coc_code)
    create(:hud_project_coc, data_source: data_source, ProjectID: 'other-project', CoCCode: selected_coc_code)
  end

  describe 'running the APR for a project' do
    let(:apr_filters) { [] }

    before do
      allow(HudReports::ReportInstance).to receive(:from_filter) do |apr_filter, *|
        apr_filters << apr_filter
        instance_double(HudReports::ReportInstance)
      end
      generator = class_double(HudApr.current_generator(report: :apr), title: 'APR')
      allow(generator).to receive(:new).and_return(double(run!: nil))
      allow(report).to receive(:apr_generator).and_return(generator)
    end

    context 'when the report filter has CoC codes' do
      let(:filter_options) { { 'coc_codes' => [selected_coc_code] } }

      it 'runs the APR for the chosen CoC codes' do
        report.send(:run_apr, pf_project)

        expect(apr_filters.sole.coc_codes).to eq([selected_coc_code])
      end
    end

    context 'when the report filter has no CoC codes' do
      it "runs the APR for the project's CoC codes" do
        report.send(:run_apr, pf_project)

        expect(apr_filters.sole.coc_codes).to eq([project_coc_code])
      end
    end
  end
end
