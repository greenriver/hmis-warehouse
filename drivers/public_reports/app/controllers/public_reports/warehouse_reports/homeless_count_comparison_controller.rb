###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module PublicReports::WarehouseReports
  class HomelessCountComparisonController < ApplicationController
    include WarehouseReportAuthorization
    include ArelHelper
    include PublicReports::WarehouseReports::PublicReportsControllerConcern

    before_action -> { add_kb_page_topics('public-report-counts', 'publishing-public-reports') }

    private def path_to_report_index
      public_reports_warehouse_reports_homeless_count_comparison_index_path
    end

    private def path_to_report(report = nil)
      report ||= @report
      public_reports_warehouse_reports_homeless_count_comparison_path(report)
    end

    private def path_to_edit(report)
      edit_public_reports_warehouse_reports_homeless_count_comparison_path(report)
    end

    private def report_source
      PublicReports::HomelessCountComparison
    end

    private def flash_interpolation_options
      { resource_name: 'Number Housed Comparison Report' }
    end

    private def default_filter_options
      if last_report.present?
        last_report.filter_object.for_params
      else
        {
          filters: {
            start: 1.years.ago.beginning_of_year.to_date,
            end: 1.years.ago.end_of_year.to_date,
            project_type_numbers: [1, 2, 8, 4],
          },
        }
      end
    end
  end
end
