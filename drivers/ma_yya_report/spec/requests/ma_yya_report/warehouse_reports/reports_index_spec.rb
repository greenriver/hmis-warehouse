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

  it 'explains that each filter narrows the report' do
    expect(response).to have_http_status(:ok)
    expect(page.at_css('.alert.alert-info').text).to include(
      'Each choice narrows the report',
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

    it 'omits the project, project group, organization, and data source inputs but keeps CoC Codes' do
      names = ['project_ids', 'project_group_ids', 'organization_ids', 'data_source_ids']

      expect(names.map { |name| page.css("select[name='filter[#{name}][]']").size }).to eq([0, 0, 0, 0])
      expect(page.css("select[name='filter[coc_codes][]']").size).to eq(1)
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
end
