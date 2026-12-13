###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'MaYyaReport::WarehouseReports::Reports#index', type: :request do
  let(:report_definition) do
    # Must match this controller's index route; WarehouseReportAuthorization#related_report
    # looks up a ReportDefinition by it to authorize the request.
    GrdaWarehouse::WarehouseReports::ReportDefinition.create!(
      url: 'ma_yya_report/warehouse_reports/reports',
      name: 'MA YYA Report',
      report_group: 'Reports',
      description: 'MA YYA Report',
    )
  end
  let(:access_group) { create(:access_group) }
  let(:role) { create(:role, can_view_all_reports: true, can_view_project_related_filters: project_filters) }
  let(:project_filters) { true }
  let(:user) do
    user = create(:user)
    role.add(user)
    access_group.add(user)
    access_group.add_viewable(report_definition)
    user
  end
  let(:page) { Nokogiri::HTML(response.body) }

  before do
    sign_in(user)
    get ma_yya_report_warehouse_reports_reports_path
  end

  it 'explains how the filters combine' do
    expect(response).to have_http_status(:ok)
    expect(page.at_css('.alert.alert-info').text).to include(
      'Projects and Project Groups add together.',
      'Every other choice narrows the report',
      'To run for a single project or organization, leave CoC Codes blank.',
    )
  end

  context 'when the user can use project-related filters' do
    it 'offers the project, project group, organization, and data source inputs' do
      names = ['project_ids', 'project_group_ids', 'organization_ids', 'data_source_ids']

      expect(names.map { |name| page.css("select[name='filter[#{name}][]']").size }).to eq([1, 1, 1, 1])
    end
  end

  context 'when the user cannot use project-related filters' do
    let(:project_filters) { false }

    it 'omits the project, organization, and data source inputs but keeps Project Groups and CoC Codes' do
      names = ['project_ids', 'organization_ids', 'data_source_ids']

      expect(names.map { |name| page.css("select[name='filter[#{name}][]']").size }).to eq([0, 0, 0])
      expect(page.css("select[name='filter[project_group_ids][]']").size).to eq(1)
      expect(page.css("select[name='filter[coc_codes][]']").size).to eq(1)
    end
  end

  context 'when prefilling the form from the latest report' do
    let(:role) { create(:role, can_view_assigned_reports: true, can_view_project_related_filters: true) }
    let(:other_user) { create(:user) }
    let(:start_input) { page.at_css("input[name='filter[start]']") }
    let(:hoh_checkbox) { page.at_css("input[type='checkbox'][name='filter[hoh_only]']") }

    before do
      MaYyaReport::Report.create!(user_id: other_user.id, options: { hoh_only: true, start: '2020-02-03' })
    end

    it 'ignores a newer report the user cannot view' do
      get ma_yya_report_warehouse_reports_reports_path

      expect(start_input['value']).not_to include('2020')
      expect(hoh_checkbox['checked']).to be_nil
    end

    it 'uses the options of the latest report the user can view' do
      MaYyaReport::Report.create!(user_id: user.id, options: { hoh_only: true, start: '2021-05-06' })
      MaYyaReport::Report.create!(user_id: other_user.id, options: { hoh_only: false, start: '2019-01-01' })
      get ma_yya_report_warehouse_reports_reports_path

      expect(start_input['value']).to include('2021')
      expect(hoh_checkbox['checked']).not_to be_nil
    end
  end

  context 'with a report in the list' do
    let!(:report) { MaYyaReport::Report.create!(user_id: user.id) }

    it 'links to the run-criteria modal for the report' do
      get ma_yya_report_warehouse_reports_reports_path

      path = criteria_ma_yya_report_warehouse_reports_report_path(report)
      expect(Nokogiri::HTML(response.body).css("a[href='#{path}'][data-loads-in-ajax-modal]").size).to eq(1)
    end
  end

  context 'when the report ran for projects the user cannot see by name' do
    let(:data_source) { create(:data_source_fixed_id) }
    let(:organization) { create(:hud_organization, data_source: data_source) }
    let!(:visible_project) do
      create(:grda_warehouse_hud_project, organization: organization, data_source: data_source)
    end
    let!(:confidential_project) do
      create(:grda_warehouse_hud_project, organization: organization, data_source: data_source, confidential: true)
    end
    let(:runner) do
      role = create(
        :role,
        name: 'Runner',
        can_view_assigned_reports: true,
        can_view_projects: true,
        can_view_project_related_filters: true,
        can_report_on_confidential_projects: true,
        can_view_confidential_project_names: true,
      )
      runner = create(:user)
      role.add(runner)
      group = create(:access_group)
      group.add(runner)
      group.add_viewable(data_source)
      runner
    end
    let!(:report) do
      MaYyaReport::Report.create!(user_id: runner.id, options: { organization_ids: [organization.id] })
    end

    it 'shows the confidential placeholder and not the confidential project name' do
      get ma_yya_report_warehouse_reports_reports_path

      expect(response.body).to include(GrdaWarehouse::Hud::Project.confidential_project_name)
      expect(response.body).to include(visible_project.ProjectName)
      expect(response.body).not_to include(confidential_project.ProjectName)
    end
  end
end
