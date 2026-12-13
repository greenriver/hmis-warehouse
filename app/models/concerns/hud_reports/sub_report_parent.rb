###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# For a report that runs HUD reports as part of its own run. Create each one with
# HudReports::ReportInstance.from_filter(..., parent_report: self); its report, question and
# cell pages then show a breadcrumb back here for viewers who can open this report.
#
# The including class provides:
#   self.url: the report definition url
#   scope viewable_by(user)
#   sub_report_return(hud_report, table:, cell:): { label:, path: } pointing at the part of this
#     report the sub-report fed, or nil. table and cell are set on a cell drill-down page.
module HudReports::SubReportParent
  extend ActiveSupport::Concern

  # @return [Hash, nil] { label:, path: }, or nil when the viewer can't open this report
  # The definition check implies can_view_any_reports, so that flag isn't checked separately.
  def sub_report_link(hud_report, user:, table: nil, cell: nil)
    return unless GrdaWarehouse::WarehouseReports::ReportDefinition.url_viewable_by?(self.class.url, user)
    return unless self.class.viewable_by(user).exists?(id)

    sub_report_return(hud_report, table: table, cell: cell)
  end
end
