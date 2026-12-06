###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'WarehouseReports::OutcomesController', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:report_viewer) }

  outcomes_reports = {
    rrh: { url: 'warehouse_reports/rrh', report_class: WarehouseReport::Outcomes::RrhReport },
    psh: { url: 'warehouse_reports/psh', report_class: WarehouseReport::Outcomes::PshReport },
    shelter: { url: 'warehouse_reports/shelter', report_class: WarehouseReport::Outcomes::EsReport },
    th: { url: 'warehouse_reports/th', report_class: WarehouseReport::Outcomes::ThReport },
  }

  # WarehouseReportAuthorization#related_report builds its URL with
  # url_for(action: :index), which resolves to warehouse_reports/rrh for every
  # outcomes scope, so the user needs access to the RRH report definition too.
  let!(:report_definitions) do
    outcomes_reports.map do |name, config|
      create(:touch_point_report, url: config[:url], name: name.to_s)
    end
  end

  before do
    Collection.maintain_system_groups
    collection.set_viewables({ reports: report_definitions.map(&:id) })
    setup_access_control(user, role, collection)
    sign_in user
  end

  outcomes_reports.each do |name, config|
    describe "#{name} report" do
      # The form offers the report class's own sub-population keys, which are not
      # registered in AvailableSubPopulations (#10129).
      config[:report_class].available_subpopulations.each_key do |sub_population|
        it "renders when filtered by the #{sub_population} sub-population" do
          get "/#{config[:url]}", params: { filter: { sub_population: sub_population } }

          expect(response).to have_http_status(:success)
        end
      end
    end
  end

  # PII policy resolution is stubbed out so display_value passes raw values through.
  describe 'supporting data table' do
    let(:client_id) { 4321 }
    let(:support) do
      WarehouseReport::Outcomes::Base::Support.new(
        clients: [[client_id, nil, 'Smith']],
        rows: [[client_id, nil]],
        headers: ['Project ID'],
      )
    end
    let(:cells) do
      get clients_warehouse_reports_psh_index_path(metric: :enrolled_clients)
      Nokogiri::HTML(response.body).css('tbody td')
    end

    before do
      allow(support).to receive(:display_value) { |value:, **| value }
      allow_any_instance_of(WarehouseReport::Outcomes::PshReport).to receive(:project_id_header).and_return('Project ID')
      allow_any_instance_of(WarehouseReport::Outcomes::PshReport).to receive(:support_for).and_return(support)
    end

    context 'when the user can view clients' do
      let!(:role) { create(:report_viewer, can_view_clients: true) }

      it 'renders a blank name as an empty cell and links a present name' do
        expect(cells[1].inner_html.strip).to eq('')
        expect(cells[2].at_css('a')['href']).to eq("/clients/#{client_id}/appropriate")
      end
    end

    context 'when the user cannot view clients' do
      it 'renders names without links' do
        expect(cells[1].inner_html.strip).to eq('')
        expect(cells[2].text.strip).to eq('Smith')
        expect(cells.css('a')).to be_empty
      end
    end
  end

  describe 'chart data attributes' do
    let(:client_id) { 987_654 }
    let(:destinations) do
      {
        data: [['successful exit to PH', 1]],
        projects_selected: false,
        support: {
          'successful exit to PH' => {
            destination: 'successful exit to PH',
            count: 1,
            client_ids: [client_id],
            detailed_destinations: { 'Rental by client' => 1 },
            support: [{ client_id: client_id, race: 'White', gender: 'Woman' }],
          },
        },
      }
    end
    let(:time_in_stabilization) do
      {
        labels: ['x', 'Jan 2024'],
        data: [['x', 'Jan 2024'], ['All', 21.0]],
        support: { 'Jan 2024' => { 'All' => { 'data' => [12, 30], 'count' => 2, 'average' => 21.0 } } },
      }
    end
    let(:chart_nodes) { Nokogiri::HTML(response.body).css('[data-controller="outcomes-chart"]') }

    before do
      # Stubbed because Reporting::Housed rows need matching service-history enrollments and there is no factory for them.
      outcomes_reports.each_value do |config|
        allow_any_instance_of(config[:report_class]).to receive(:destinations).and_return(destinations)
        allow_any_instance_of(config[:report_class]).to receive(:time_in_stabilization_data).and_return(time_in_stabilization)
      end
    end

    it 'keeps client-level fields out of the destination, makeup and time chart data' do
      get warehouse_reports_psh_index_path

      destination = chart_nodes.find { |n| n['data-outcomes-chart-kind-value'] == 'destination' }
      expect(JSON.parse(destination['data-outcomes-chart-data-value'])).to eq(
        'data' => [['successful exit to PH', 1]],
        'support' => { 'successful exit to PH' => { 'detailed_destinations' => { 'Rental by client' => 1 } } },
      )

      makeup = chart_nodes.select { |n| n['data-outcomes-chart-kind-value'] == 'makeup' }
      expect(makeup.size).to eq(3)
      makeup.each do |node|
        support = JSON.parse(node['data-outcomes-chart-data-value'])['support']
        expect(support).not_to be_empty
        expect(support.values.map { |m| m['All'] }).to all(eq('numerator' => 0, 'denominator' => 0))
      end

      empty_time = chart_nodes.select do |n|
        n['data-outcomes-chart-kind-value'] == 'time' && !n['class'].to_s.split.include?('jTimeInStabilizationChart')
      end
      expect(empty_time.size).to eq(3)
      empty_time.each do |node|
        support = JSON.parse(node['data-outcomes-chart-data-value'])['support']
        expect(support).not_to be_empty
        expect(support.values.map { |m| m['All'] }).to all(eq('count' => 0))
      end

      time = chart_nodes.find { |n| n['class'].to_s.split.include?('jTimeInStabilizationChart') }
      expect(JSON.parse(time['data-outcomes-chart-data-value'])).to eq(
        'labels' => ['x', 'Jan 2024'],
        'data' => [['x', 'Jan 2024'], ['All', 21.0]],
        'support' => { 'Jan 2024' => { 'All' => { 'count' => 2 } } },
      )
    end

    outcomes_reports.each do |name, config|
      it "keeps client-level fields out of every chart container on the #{name} page" do
        get "/#{config[:url]}"

        expect(chart_nodes.size).to be >= 5
        chart_nodes.each do |node|
          expect(node['data-outcomes-chart-data-value']).not_to match(/client_id|race|gender|#{client_id}/),
                                                                "#{node['data-outcomes-chart-kind-value']} chart leaks client data"
        end
      end
    end

    context 'when the user cannot view client details' do
      it 'leaves the support url off the chart containers' do
        get warehouse_reports_psh_index_path

        nodes = Nokogiri::HTML(response.body).css('[data-controller="outcomes-chart"]')
        expect(nodes.size).to eq(10)
        expect(nodes.map { |n| n['data-outcomes-chart-support-url-value'] }).to all(be_nil)
      end
    end

    context 'when the user can view client details' do
      let!(:role) { create(:report_viewer, can_view_clients: true) }

      it 'sets the support url on every chart container' do
        get warehouse_reports_psh_index_path

        nodes = Nokogiri::HTML(response.body).css('[data-controller="outcomes-chart"]')
        expect(nodes.size).to eq(10)
        expect(nodes.map { |n| n['data-outcomes-chart-support-url-value'] }).to all(start_with('/warehouse_reports/psh/clients?'))
      end
    end
  end
end
