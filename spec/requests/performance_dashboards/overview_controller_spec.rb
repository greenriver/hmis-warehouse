###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../shared_contexts/hud_enrollment_builders'
require_relative '../../shared_contexts/performance_dashboard_helpers'

RSpec.describe 'PerformanceDashboards::OverviewController', type: :request do
  include_context 'HUD enrollment builders'
  include_context 'performance dashboard helpers'

  let(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer) }
  let!(:overview_report) { create(:touch_point_report, url: 'performance_dashboards/overview', name: 'overview') }
  let!(:household_report) { create(:touch_point_report, url: 'performance_dashboards/household', name: 'household') }

  let!(:project) { create_project(project_type: 0) }
  let!(:other_project) { create_project(project_type: 0) }

  let(:filter_params) do
    {
      start: '2024-01-01',
      end: '2024-12-31',
      project_type_codes: ['es_entry_exit'],
      require_service_during_range: true,
    }
  end

  before do
    # A: enrolled and entering. B: enrolled and exiting. C: outside the range.
    # D: enrolled and exiting in a project the user can't see.
    create_enrollment(client: create_client_with_warehouse_link, project: project, entry_date: '2024-03-01')
    create_enrollment(client: create_client_with_warehouse_link, project: project, entry_date: '2023-06-01', exit_date: '2024-08-01')
    create_enrollment(client: create_client_with_warehouse_link, project: project, entry_date: '2022-03-01', exit_date: '2022-04-01')
    create_enrollment(client: create_client_with_warehouse_link, project: other_project, entry_date: '2024-03-01', exit_date: '2024-09-01')
    rebuild_service_history_and_clear_cache

    Collection.maintain_system_groups
    collection.set_viewables({ reports: [overview_report.id, household_report.id], projects: [project.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  it 'renders the overview without running the hero count queries' do
    sql = []
    callback = ->(*, payload) { sql << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
      get performance_dashboards_overview_index_path, params: { filters: filter_params }
    end

    expect(response).to have_http_status(:ok)
    expect(sql.grep(/COUNT\((DISTINCT )?"service_history_enrollments"\."(client_id|household_id)"\)/)).to be_empty
    placeholders = Nokogiri::HTML(response.body).css('.rollup').map { |n| n['data-partial'] }
    expect(placeholders).to include('hero_enrolled', 'hero_entering', 'hero_exiting')
  end

  it 'counts enrolled clients in visible projects, excluding the out-of-range client and the client in a hidden project' do
    get section_performance_dashboards_overview_index_path(partial: 'hero_enrolled'), params: { filters: filter_params }, xhr: true

    expect(Nokogiri::HTML(response.body).at_css('.hero-value-prs1').text.strip).to eq('2')
  end

  it 'returns the entering count for the filter' do
    get section_performance_dashboards_overview_index_path(partial: 'hero_entering'), params: { filters: filter_params }, xhr: true

    expect(Nokogiri::HTML(response.body).at_css('.hero-value-prs1').text.strip).to eq('1')
  end

  it 'counts exiting clients in visible projects, excluding the client in a hidden project' do
    get section_performance_dashboards_overview_index_path(partial: 'hero_exiting'), params: { filters: filter_params }, xhr: true

    expect(Nokogiri::HTML(response.body).at_css('.hero-value-prs1').text.strip).to eq('1')
  end

  it 'returns the household dashboard enrolled count from the overview hero partial' do
    get section_performance_dashboards_household_index_path(partial: 'hero_enrolled'), params: { filters: filter_params }, xhr: true

    expect(response).to have_http_status(:ok)
    expect(Nokogiri::HTML(response.body).at_css('.hero-value-prs1').text.strip).to eq('2')
    expect(Nokogiri::HTML(response.body).at_css('.hero-unit-prs1').text).to include('Household')
  end

  it 'refuses a section name that is not on the allow-list' do
    expect do
      get section_performance_dashboards_overview_index_path(partial: 'hero_counts'), params: { filters: filter_params }, xhr: true
    end.to raise_error(RuntimeError, 'Rollup not in allowlist')
  end

  it 'does not render a hero count for a user without access to the report' do
    other_user = create(:acl_user)
    other_collection = create(:collection)
    other_collection.set_viewables({ reports: [], projects: [project.id] })
    setup_access_control(other_user, role, other_collection)
    sign_in other_user

    get section_performance_dashboards_overview_index_path(partial: 'hero_enrolled'), params: { filters: filter_params }, xhr: true

    expect(response).to redirect_to(other_user.my_root_path)
  end
end
