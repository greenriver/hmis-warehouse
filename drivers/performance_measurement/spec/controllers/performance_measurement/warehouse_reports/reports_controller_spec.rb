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
      let(:user) { create(:acl_user) }
      let(:role_permissions) { { can_view_projects: true, can_view_assigned_reports: true } }
      let(:collection) { create(:collection) }
      let!(:open_project) { create(:hud_project, ProjectName: 'Open Shelter') }
      let!(:confidential_project) { create(:hud_project, ProjectName: 'Hidden Shelter', confidential: true) }
      let(:details) { [{ open_project.id.to_s => 1500 }, { confidential_project.id.to_s => 7 }, { '0' => 3 }] }

      before do
        Collection.maintain_system_groups
        collection.set_viewables({ projects: [open_project.id, confidential_project.id] })
        setup_access_control(user, create(:role, **role_permissions), collection)
        sign_in user
      end

      it 'lists projects under Project and Days headers by the name the viewer may see' do
        html = controller.view_context.formatted_cell(details, 'reporting_days_in_es_bed_details')
        page = Capybara.string(html.to_s)

        expect(page.all('th').map(&:text)).to eq(['Project', 'Days'])
        expect(page.text).to include('Open Shelter', GrdaWarehouse::Hud::Project.confidential_project_name)
        expect(page.text).not_to include('Hidden Shelter')
      end

      it 'shows only the day count for the project being viewed' do
        expect(controller.view_context.formatted_cell(details, 'reporting_days_in_es_bed_details', project_id: open_project.id)).to eq(1500)
      end

      context 'when the viewer may see confidential project names' do
        let(:role_permissions) { super().merge(can_view_confidential_project_names: true) }

        it 'shows the confidential project by its real name' do
          html = controller.view_context.formatted_cell(details, 'reporting_days_in_es_bed_details')
          page = Capybara.string(html.to_s)

          expect(page.text).to include('Open Shelter', 'Hidden Shelter')
        end
      end
    end

    it 'renders a nested true value through the yes_no helper' do
      page = render_cell([{ 'flag' => true }])

      expect(page.all('td').map(&:text)).to eq([Capybara.string(controller.view_context.yes_no(true)).text])
    end
  end
end
