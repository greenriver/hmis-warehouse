###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'support/shared_examples/report_visibility_examples'

RSpec.describe 'Returning from a Project Pass/Fail APR', type: :request do
  include_context 'report visibility users'

  let(:report_class) { ProjectPassFail::ProjectPassFail }
  let(:report_definition_url) { 'project_pass_fail/warehouse_reports/project_pass_fail' }
  let(:report_attributes) do
    {
      options: { 'filters' => {} },
      completed_at: Time.current,
      thresholds: { universal_data_element_threshold: 2, utilization_range_min: 65, utilization_range_max: 105, timeliness_threshold: 3 },
    }
  end
  let(:apr_definition) { create(:touch_point_report, url: GrdaWarehouse::WarehouseReports::ReportDefinition.hud_url(:aprs), name: 'APR') }
  let(:hud_project) { create(:hud_project) }
  let(:apr) do
    create(
      :hud_reports_report_instance,
      user_id: own_reports_user.id,
      report_name: 'Annual Performance Report - FY 2026',
      options: { 'report_version' => 'fy2026' },
      parent_report: own_report,
    )
  end
  # The summary partial compares every rate to a threshold, so each needs a value.
  let!(:pf_project) do
    rates = ProjectPassFail::Project.column_names.grep(/_(rate|count)\z/).index_with(0)
    ProjectPassFail::Project.create!(project_pass_fail: own_report, project: hud_project, apr: apr, average_days_to_enter_entry_date: 0, **rates.symbolize_keys)
  end
  let(:report_path) { project_pass_fail_warehouse_reports_project_pass_fail_path(own_report) }

  before do
    collection.set_viewables({ reports: [report_definition.id, apr_definition.id] })
    Rails.cache.clear
    sign_in(own_reports_user)
  end

  def crumbs
    Nokogiri::HTML(response.body).css('.crumbs a').map { |a| [a.text.strip, a['href']] }
  end

  it 'gives each project summary an id the return link can target' do
    get report_path

    expect(Nokogiri::HTML(response.body).at_css("#pass-fail-project-#{pf_project.id} a.btn")['href']).to eq(hud_reports_apr_path(apr))
  end

  it 'links the APR back to the project it was run for' do
    get hud_reports_apr_path(apr)

    expect(response).to have_http_status(:ok)
    expect(crumbs).to include(['« Project Pass/Fail Report', "#{report_path}#pass-fail-project-#{pf_project.id}"])
  end

  it 'leaves out the return link when the viewer cannot open the Pass/Fail report' do
    collection.set_viewables({ reports: [apr_definition.id] })
    Rails.cache.clear

    get hud_reports_apr_path(apr)

    expect(response).to have_http_status(:ok)
    expect(crumbs.map(&:last)).to all(satisfy { |href| !href.start_with?(report_path) })
    expect(response.body).not_to include('Project Pass/Fail Report')
  end
end
