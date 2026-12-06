###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Data attributes for chart containers driven by the outcomes-chart controller.
module OutcomesReportHelper
  # Destination, Makeup and Time report hashes carry client-level rows for the support page. The
  # chart scripts read only the fields kept here, so only those reach the page.
  OUTCOMES_CHART_SLIMMERS = {
    'destination' => :slim_outcomes_destination_data,
    'makeup' => :slim_outcomes_makeup_data,
    'time' => :slim_outcomes_time_data,
  }.freeze

  # The support url is blank when the user can't see client details; the chart ignores clicks then.
  def outcomes_chart_attributes(kind, data, metric, legend_selector: nil)
    slimmer = OUTCOMES_CHART_SLIMMERS[kind]
    data = send(slimmer, data) if slimmer && data.is_a?(Hash)
    support_url = polymorphic_path(@report.clients_path_array, passed_params.merge(metric: metric)) if @report.can_see_client_details?(current_user)
    {
      controller: 'outcomes-chart',
      outcomes_chart_kind_value: kind,
      outcomes_chart_data_value: (data.is_a?(Hash) ? data : {}).to_json,
      outcomes_chart_support_url_value: support_url,
      outcomes_chart_legend_selector_value: legend_selector,
    }.compact
  end

  private def slim_outcomes_destination_data(data)
    {
      data: data[:data],
      support: (data[:support] || {}).transform_values { |row| { detailed_destinations: row[:detailed_destinations] } },
    }
  end

  private def slim_outcomes_makeup_data(data)
    support = (data[:support] || {}).transform_values do |by_project|
      by_project.transform_values { |row| row.slice('numerator', 'denominator') }
    end
    { labels: data[:labels], data: data[:data], support: support }
  end

  private def slim_outcomes_time_data(data)
    support = (data[:support] || {}).transform_values do |by_project|
      by_project.transform_values { |row| row.slice('count') }
    end
    { labels: data[:labels], data: data[:data], support: support }
  end
end
