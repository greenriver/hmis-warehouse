###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PerformanceMeasurement::WarehouseReports::ReportsController, type: :controller do
  describe '#formatted_cell' do
    def render_cell(value)
      Capybara.string(controller.view_context.formatted_cell(value, 'some_key').to_s)
    end

    it 'renders an array of hashes as a table' do
      page = render_cell([{ 'age' => 25 }, { 'age' => 30 }])

      expect(page).not_to have_css('pre')
      expect(page).to have_css('table th', text: 'Age', count: 1)
      expect(page.all('td').map(&:text)).to eq(['25', '30'])
    end

    it 'renders a nested value as JSON in a pre tag' do
      value = { 'members' => [{ 'age' => 5 }] }
      page = render_cell(value)

      expect(page).not_to have_css('table')
      expect(JSON.parse(page.find('pre').text)).to eq(value)
    end

    it 'renders a nested true value through the yes_no helper' do
      page = render_cell([{ 'flag' => true }])

      expect(page.all('td').map(&:text)).to eq([Capybara.string(controller.view_context.yes_no(true)).text])
    end
  end
end
