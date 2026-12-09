###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Version three data quality report show page', type: :request do
  let(:confidential_name) { GrdaWarehouse::Hud::Project.confidential_project_name }
  let!(:collection) { create(:collection) }
  let!(:user) { create(:acl_user) }
  let!(:report_definition) do
    GrdaWarehouse::WarehouseReports::ReportDefinition.create!(
      url: 'warehouse_reports/project/data_quality',
      name: 'Project Data Quality',
      report_group: 'Reports',
      description: 'Project Data Quality',
    )
  end
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:first_project) { create(:hud_project, data_source: data_source, ProjectName: 'Shelter A', ProjectType: 1, confidential: true) }
  let!(:second_project) { create(:hud_project, data_source: data_source, ProjectName: 'Shelter B', ProjectType: 1, confidential: true) }
  let!(:project_group) { create(:project_group, projects: [first_project, second_project]) }
  # The page does math on these stored values, so they can't be nil.
  let(:stored_numbers) do
    percents = ['name', 'ssn', 'dob', 'veteran', 'ethnicity', 'race'].flat_map do |field|
      ["missing_#{field}_percent", "refused_#{field}_percent"]
    end
    percents += ['disabling_condition', 'prior_living_situation', 'destination', 'income_at_entry', 'income_at_exit'].flat_map do |field|
      ["missing_#{field}_percentage", "refused_#{field}_percentage"]
    end
    by_project = ['incorrect_dob', 'missing_nights', 'service_after_close', 'individuals_at_family_projects', 'families_at_individual_projects', 'enrollments_with_no_service']
    utilization = { 'counts' => { 'capacity' => 10, 'average_daily' => 5, 'average_daily_percentage' => 90 } }

    percents.index_with(0).merge(by_project.index_with({})).merge(
      'total_clients' => 2,
      'total_active_clients' => 2,
      'bed_utilization_totals' => utilization,
      'unit_utilization_totals' => utilization,
      'length_of_stay_totals' => { 'buckets' => { '0-7' => 2 } },
      'households' => {},
      'average_timeliness_of_entry' => { 'data' => {} },
      'average_timeliness_of_exit' => { 'data' => {} },
    )
  end
  let!(:report) do
    create(
      :data_quality_report_version_three,
      project_group: project_group,
      requestor_id: user.id,
      report: stored_numbers.merge(
        'bed_utilization' => {
          'labels' => ['2016-01-01'],
          'data' => { 'Shelter A' => [1], 'Shelter B' => [2], 'Total' => [3] },
        },
        'project_missing' => {
          'Shelter A' => { 'labels' => ['name'], 'data' => { 'Complete' => [90] } },
          'Shelter B' => { 'labels' => ['name'], 'data' => { 'Complete' => [80] } },
        },
      ),
    )
  end

  def grant(role)
    Collection.maintain_system_groups
    collection.set_viewables({ reports: [report_definition.id], projects: [first_project.id, second_project.id], project_groups: [project_group.id] })
    setup_access_control(user, role, collection)
    sign_in(user)
  end

  def chart_scripts
    Nokogiri::HTML(response.body).css('script').map(&:text).join
  end

  it 'labels a confidential project in the chart data for a user who cannot see its name' do
    grant(create(:role, can_view_assigned_reports: true, can_view_projects: true))

    get project_group_data_quality_report_path(project_group.id, report.id)

    expect(response).to have_http_status(:ok)
    expect(chart_scripts).to include(confidential_name)
    expect(chart_scripts).not_to include('Shelter A', 'Shelter B')
  end

  it 'shows a confidential project name in the chart data to a user who can see it' do
    grant(create(:role, can_view_assigned_reports: true, can_view_projects: true, can_view_confidential_project_names: true))

    get project_group_data_quality_report_path(project_group.id, report.id)

    expect(response).to have_http_status(:ok)
    expect(chart_scripts).to include('Shelter A', 'Shelter B')
  end
end
