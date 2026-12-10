###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The layout renders the ajax modal and the inactive-session modal. Chart
# drill-downs must open the ajax modal only.
RSpec.feature 'RRH/PSH chart drill-down modal', type: :rails_system do
  include_context 'RailsSystemHelper'

  chart_classes = ['Time', 'Makeup', 'Returns', 'Destination']

  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer) }
  let(:support_url) { clients_warehouse_reports_psh_index_path(metric: :enrolled_clients) }
  let(:month) { Date.current.end_of_month.to_s }

  # The handlers read different fields of the chart instance and click point;
  # this gives each class the shape it needs.
  def follow_link_script(chart_class, name: 'All', id: 'destination-group')
    <<~JS
      App.WarehouseReports.Rrh.#{chart_class}.prototype._follow_link.call(
        { support_url: '#{support_url}', data: { labels: ['x', '#{month}', '#{month}'] } },
        { index: 0, id: #{id.to_json}, name: #{name.to_json} }
      )
    JS
  end

  describe 'a user who can view the report', js: true do
    let!(:report_definitions) do
      ['rrh', 'psh', 'shelter', 'th'].map do |name|
        create(:touch_point_report, url: "warehouse_reports/#{name}", name: name)
      end
    end

    before do
      Collection.maintain_system_groups
      collection.set_viewables({ reports: report_definitions.map(&:id) })
      setup_access_control(user, role, collection)
      sign_in_user(user)
      visit warehouse_reports_psh_index_path
    end

    chart_classes.each do |chart_class|
      it "opens only the ajax modal for a #{chart_class} chart click" do
        page.execute_script(follow_link_script(chart_class))

        expect(page).to have_css('#ajax-modal', text: /supporting data/i)
        expect(page).to have_css('.modal.show', count: 1)
        expect(page).to have_css('#ajax-modal.show')
        expect(page).to have_no_css('#inactive-session-modal .modal.show')
      end
    end

    {
      'Time' => { name: 'A & B', param: 'selected_project=A%20%26%20B' },
      'Makeup' => { name: 'A & B', param: 'selected_project=A%20%26%20B' },
      'Returns' => { name: 'A & B', param: 'selected_project=A%20%26%20B' },
      'Destination' => { id: 'A & B', param: 'destination=A%20%26%20B' },
    }.each do |chart_class, expected|
      it "encodes an ampersand in the #{chart_class} chart click param" do
        page.execute_script(<<~JS)
          window.requestedUrls = [];
          var originalAjax = $.ajax;
          $.ajax = function(options) {
            window.requestedUrls.push(options.url);
            return originalAjax.apply($, arguments);
          };
        JS
        page.execute_script(follow_link_script(chart_class, **expected.slice(:name, :id)))

        requested = page.evaluate_script('window.requestedUrls')
        expect(requested.size).to eq(1)
        expect(requested.first).to include(expected[:param])
      end
    end
  end

  describe 'a user who cannot view the report', js: true do
    before { sign_in_user(user) }

    it 'navigates the whole page instead of rendering the response in the modal' do
      visit edit_account_path

      page.execute_script("window.ajaxModalInstance.loadUrl('#{support_url}')")

      expect(page).to have_current_path(user.my_root_path)
      expect(page).to have_no_css('#ajax-modal.show')
    end
  end
end
