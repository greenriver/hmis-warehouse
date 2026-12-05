###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# The layout renders the ajax modal and the inactive-session modal. Data quality
# chart drill-downs must open the ajax modal only.
RSpec.feature 'Data quality chart drill-down modal', type: :rails_system do
  include_context 'RailsSystemHelper'

  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer) }
  # The handlers append their keys to the support url; the trailing "x=" absorbs them.
  let(:support_url) { "#{clients_warehouse_reports_psh_index_path(metric: :enrolled_clients)}&x=" }

  # Each handler reads different fields of the chart instance and click point.
  let(:handler_calls) do
    {
      'Income' => {
        this: { data: { labels: ['Earned'] } },
        point: { x: 0, name: 'Earned' },
      },
      'NoIncome' => {
        this: { chart: :categories },
        point: { index: 0 },
      },
      'PHDestination' => {
        this: { data: { projects: { 'Project A' => 1 } } },
        point: { name: 'Project A' },
      },
      'Completeness' => {
        this: { columns: ['name'], project_id: 1 },
        point: { x: 0, id: 'Missing / Null' },
      },
      'TimeToEnter' => {
        this: { data: { projects: { 'Project A' => 1 } } },
        point: { name: 'Project A' },
      },
      'TimeToExit' => {
        this: { data: { projects: { 'Project A' => 1 } } },
        point: { name: 'Project A' },
      },
      'TimeInProgram' => {
        this: { data: { projects: { 'Project A' => 1 }, labels: ['0-7'], ranges: { '0-7' => 'r1' } } },
        point: { index: 0, name: 'Project A' },
      },
    }
  end

  def follow_link_script(chart_class)
    call = handler_calls.fetch(chart_class)
    fake_this = call[:this].merge(support_url: support_url)
    fake_this_js = fake_this.to_json.sub('"chart":"categories"', '"chart":{"categories":function() { return ["No Income"]; }}')
    <<~JS
      App.DataQualityReports.#{chart_class}.prototype._follow_link.call(
        #{fake_this_js},
        #{call[:point].to_json}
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

    ['Income', 'NoIncome', 'PHDestination', 'Completeness', 'TimeToEnter', 'TimeToExit', 'TimeInProgram'].each do |chart_class|
      it "opens only the ajax modal for a #{chart_class} chart click" do
        page.execute_script(follow_link_script(chart_class))

        expect(page).to have_css('#ajax-modal', text: /supporting data/i)
        expect(page).to have_css('.modal.show', count: 1)
        expect(page).to have_css('#ajax-modal.show')
        expect(page).to have_no_css('#inactive-session-modal .modal.show')
      end
    end
  end
end
