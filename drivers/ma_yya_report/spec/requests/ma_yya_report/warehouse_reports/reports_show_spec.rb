###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'MaYyaReport::WarehouseReports::Reports#show', type: :request do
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
  let(:role) { create(:role, can_view_all_reports: true) }
  let(:user) do
    user = create(:user)
    role.add(user)
    access_group = create(:access_group)
    access_group.add(user)
    access_group.add_viewable(report_definition)
    user
  end
  let(:report) { MaYyaReport::Report.create!(user_id: user.id) }

  before { sign_in(user) }

  it 'links to the run-criteria modal' do
    get ma_yya_report_warehouse_reports_report_path(report)

    path = criteria_ma_yya_report_warehouse_reports_report_path(report)
    expect(Nokogiri::HTML(response.body).css("a[href='#{path}'][data-loads-in-ajax-modal]").size).to eq(1)
  end
end
