###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module OutcomesReportHelper
  # The destination, makeup and time report hashes carry client-level rows for the support page.
  # Only the fields the chart scripts read are kept, so only those reach the page.
  def slim_outcomes_destination_data(data)
    {
      data: data[:data],
      support: (data[:support] || {}).transform_values { |row| { detailed_destinations: row[:detailed_destinations] } },
    }
  end

  def slim_outcomes_makeup_data(data)
    support = (data[:support] || {}).transform_values do |by_project|
      by_project.transform_values { |row| row.slice('numerator', 'denominator') }
    end
    { labels: data[:labels], data: data[:data], support: support }
  end

  def slim_outcomes_time_data(data)
    support = (data[:support] || {}).transform_values do |by_project|
      by_project.transform_values { |row| row.slice('count') }
    end
    { labels: data[:labels], data: data[:data], support: support }
  end
end
