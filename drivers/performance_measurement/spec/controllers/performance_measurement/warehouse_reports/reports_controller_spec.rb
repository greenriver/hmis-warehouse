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

    context 'with bed details' do
      let(:user) { create(:user) }
      let!(:open_project) { create(:hud_project, ProjectName: 'Open Shelter') }
      let!(:confidential_project) { create(:hud_project, ProjectName: 'Hidden Shelter', confidential: true) }
      let(:details) { [{ open_project.id.to_s => 1500 }, { confidential_project.id.to_s => 7 }, { '0' => 3 }] }

      before { sign_in user }

      def bed_detail_rows(project_id: nil)
        html = controller.view_context.formatted_cell(details, 'reporting_days_in_es_bed_details', project_id: project_id)
        page = Capybara.string(html.to_s)
        [page.all('th').map(&:text), *page.all('tr').map { |tr| tr.all('td').map(&:text) }.reject(&:empty?)]
      end

      it 'lists each project by the name the viewer may see, with its day count' do
        confidential_name = GrdaWarehouse::Hud::Project.confidential_project_name

        expect(bed_detail_rows).to eq(
          [
            ['Project', 'Days'],
            ['Open Shelter', '1,500'],
            [confidential_name, '7'],
            [confidential_name, '3'],
          ],
        )
        expect(confidential_name).not_to eq('Hidden Shelter')
      end

      it 'shows only the day count for the project being viewed' do
        expect(controller.view_context.formatted_cell(details, 'reporting_days_in_es_bed_details', project_id: open_project.id)).to eq(1500)
      end
    end

    it 'renders a nested true value through the yes_no helper' do
      page = render_cell([{ 'flag' => true }])

      expect(page.all('td').map(&:text)).to eq([Capybara.string(controller.view_context.yes_no(true)).text])
    end
  end
end
