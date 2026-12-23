###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'PerformanceMeasurement::WarehouseReports::ReportsController#clients bed details', type: :request do
  let(:user) { create(:acl_user) }
  let(:role) { create(:role, can_view_assigned_reports: true, can_view_projects: true, can_view_clients: true) }
  let(:collection) { create(:collection) }
  # The viewer's own projects exclude any without an organization
  let(:organization) { create(:hud_organization) }
  let!(:report_definition) { create(:touch_point_report, url: 'performance_measurement/warehouse_reports/reports', name: 'CoC Performance Measurement Dashboard') }
  let!(:my_project) { create(:hud_project, ProjectName: 'My Emergency Shelter', project_type: 1, organization: organization, data_source: organization.data_source) }
  let(:report) { PerformanceMeasurement::Report.create!(user_id: user.id, goal_configuration: create(:performance_measurement_goal)) }
  let(:key) { :length_of_homeless_stay_average }

  before do
    # Permission lookups are cached in Rails.cache, which outlives each example's transaction.
    Rails.cache.clear
    Collection.maintain_system_groups
    PerformanceMeasurement::Project.create!(report_id: report.id, project_id: my_project.id)
    PerformanceMeasurement::Result.create!(report_id: report.id, project_id: my_project.id, field: key, title: 'Length of Homeless Stay', system_level: false)
    grant_projects([my_project])
    sign_in user
  end

  def grant_projects(projects)
    collection.set_viewables({ reports: [report_definition.id], projects: projects.map(&:id) })
    setup_access_control(user, role, collection)
  end

  # A client served by the viewer's project who also stayed in each of the given TH projects
  def add_client(th_projects)
    source_client = create(:hud_client)
    PerformanceMeasurement::Client.create!(
      report_id: report.id,
      client_id: source_client.id,
      reporting_days_in_es_bed_details: [{ my_project.id => 12 }],
      reporting_days_in_th_bed_details: th_projects.map { |project| { project.id => 34 } },
    )
    PerformanceMeasurement::ClientProject.create!(
      report_id: report.id,
      client_id: source_client.id,
      project_id: my_project.id,
      for_question: :days_in_homeless_bed,
      period: 'reporting',
    )
  end

  def drilldown
    get performance_measurement_warehouse_reports_report_clients_path(report, key: key, project_id: my_project.id)
    expect(response).to have_http_status(:ok)
    Capybara.string(response.body)
  end

  def project_query_count
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].include?('FROM "Project"') }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { drilldown }
    count
  end

  it 'hides the name of another project a client stayed in when the viewer has no access to it' do
    add_client([create(:hud_project, ProjectName: 'Other Agency Housing', project_type: 2)])
    page = drilldown

    expect(page.all('td table td').map(&:text)).to eq([GrdaWarehouse::Hud::Project.confidential_project_name, '34'])
    expect(page.text).not_to include('Other Agency Housing')
  end

  it 'loads project names with the same number of project queries however many projects and clients are listed' do
    th_projects = Array.new(5) { |i| create(:hud_project, ProjectName: "Housing #{i}", project_type: 2) }
    grant_projects([my_project] + th_projects)
    add_client(th_projects.first(1))
    baseline = project_query_count
    add_client(th_projects[1, 2])
    add_client(th_projects[3, 2])

    expect(baseline).to be_positive
    expect(project_query_count).to eq(baseline)
    expect(response.body).to include(*th_projects.map(&:ProjectName))
  end
end
