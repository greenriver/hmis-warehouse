###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'performance_dashboards/overview/_hero_counts', type: :view do
  let(:report) do
    instance_double(
      PerformanceDashboards::Overview,
      enrolled_total_count: 1234,
      entering_total_count: 56,
      exiting_total_count: 7,
      performance_type: 'Client',
    )
  end

  before { assign(:report, report) }

  it 'renders the enrolled, entering and exiting counts in order with delimiters' do
    render

    doc = Nokogiri::HTML(rendered)
    labels = doc.css('.hero-label-prs1').map { |n| n.text.strip }
    values = doc.css('.hero-value-prs1').map { |n| n.text.strip }
    expect(labels.zip(values)).to eq([['Enrolled', '1,234'], ['Entering', '56'], ['Exiting', '7']])
  end

  it 'labels each count with the pluralized performance type' do
    render

    units = Nokogiri::HTML(rendered).css('.hero-unit-prs1').map { |n| n.text.strip }
    expect(units).to eq(['Unique Clients'] * 3)
  end
end
