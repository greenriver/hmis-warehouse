###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Leaves drilldown links off the report page when DataQualityReportsController#support would refuse them.
module DataQualityReportsHelper
  def dq_support_path(support_path)
    support_path if can_view_dq_drilldowns?
  end

  # Data attributes for a chart container driven by the data-quality-chart controller.
  def dq_chart_attributes(kind, data, support_url, project_id: nil)
    attributes = {
      controller: 'data-quality-chart',
      data_quality_chart_kind_value: kind,
      data_quality_chart_data_value: (data.is_a?(Hash) ? data : {}).to_json,
      data_quality_chart_support_url_value: support_url,
    }
    attributes[:data_quality_chart_project_id_value] = project_id if project_id
    attributes
  end

  # Empty when drilldowns are refused; the chart scripts skip click-through on an empty URL.
  def dq_support_url(support_path, params)
    path = dq_support_path(support_path)
    path ? polymorphic_path(path, params) : ''
  end

  # Renders the block's content without a link when drilldowns are refused.
  def dq_support_link_to(support_path, params, **html_options, &block)
    path = dq_support_path(support_path)
    return capture(&block) unless path

    link_to(polymorphic_path(path, params), **html_options, &block)
  end
end
